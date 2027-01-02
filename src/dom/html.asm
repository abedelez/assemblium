; src/dom/html.asm - Pure x86-64 HTML5 Tokenizer, Tree Builder & DOM API
; Zero libc, zero external libraries.

%include "syscall.inc"
%include "abi.inc"

extern mem_alloc_pages, mem_free_pages
extern arena_init, arena_alloc, arena_alloc_unaligned, arena_strdup, arena_reset, arena_free
extern mem_copy, mem_zero
extern str_len, str_casecmp, str_eq, str_eq_ci, str_find_substr_ci
extern dec_to_i64, hex_to_u64

section .rodata

; Static NUL-terminated tag names indexed by TAG_* (0..43)
align 16
vec_amp16:        times 16 db '&'

tname_none:       db "", 0
tname_html:       db "html", 0
tname_head:       db "head", 0
tname_title:      db "title", 0
tname_style:      db "style", 0
tname_script:     db "script", 0
tname_body:       db "body", 0
tname_h1:         db "h1", 0
tname_h2:         db "h2", 0
tname_h3:         db "h3", 0
tname_h4:         db "h4", 0
tname_h5:         db "h5", 0
tname_h6:         db "h6", 0
tname_p:          db "p", 0
tname_div:        db "div", 0
tname_section:    db "section", 0
tname_article:    db "article", 0
tname_main:       db "main", 0
tname_header:     db "header", 0
tname_nav:        db "nav", 0
tname_footer:     db "footer", 0
tname_a:          db "a", 0
tname_ul:         db "ul", 0
tname_ol:         db "ol", 0
tname_li:         db "li", 0
tname_pre:        db "pre", 0
tname_code:       db "code", 0
tname_blockquote: db "blockquote", 0
tname_b:          db "b", 0
tname_i:          db "i", 0
tname_hr:         db "hr", 0
tname_br:         db "br", 0
tname_table:      db "table", 0
tname_tr:         db "tr", 0
tname_th:         db "th", 0
tname_td:         db "td", 0
tname_img:        db "img", 0
tname_span:       db "span", 0
tname_form:       db "form", 0
tname_input:      db "input", 0
tname_button:     db "button", 0
tname_label:      db "label", 0
tname_center:     db "center", 0
tname_link:       db "link", 0
tname_canvas:     db "canvas", 0
tname_svg:        db "svg", 0
tname_video:      db "video", 0
tname_object:     db "object", 0
tname_details:    db "details", 0
tname_summary:    db "summary", 0
tname_dialog:     db "dialog", 0
tname_template:   db "template", 0
tname_select:     db "select", 0
tname_textarea:   db "textarea", 0
tname_picture:    db "picture", 0
tname_source:     db "source", 0
tname_unknown:    db "unknown", 0
tname_audio:      db "audio", 0
tname_slot:       db "slot", 0
tname_aside:      db "aside", 0
tname_noscript:   db "noscript", 0

; Tag aliases
tname_strong:     db "strong", 0
tname_em:         db "em", 0

; Void tag extra names (br, hr, img, input handled by TAG_*)
vname_meta:       db "meta", 0
vname_link:       db "link", 0
vname_area:       db "area", 0
vname_base:       db "base", 0
vname_col:        db "col", 0
vname_embed:      db "embed", 0
vname_param:      db "param", 0
vname_source:     db "source", 0
vname_track:      db "track", 0
vname_wbr:        db "wbr", 0

; Special skipped subtrees and raw-text closing patterns
s_noscript:       db "noscript", 0
s_end_noscript:   db "</noscript"
s_svg:            db "svg", 0
s_end_svg:        db "</svg"
s_end_script:     db "</script"
s_end_style:      db "</style"

; Common attribute names
s_attr_id:        db "id", 0
s_attr_class:     db "class", 0
s_attr_value:     db "value", 0
s_attr_onclick:   db "onclick", 0
s_attr_href:      db "href", 0
s_pseudo_link:    db "link", 0
s_pseudo_root:    db "root", 0
s_pseudo_fchild:  db "first-child", 0
s_data_pfx:       db "data:", 0
s_b64_marker:     db ";base64", 0
s_tag_dl:         db "dl", 0
s_tag_meta:       db "meta", 0
s_tag_base:       db "base", 0
s_tag_dt:         db "dt", 0
s_tag_dd:         db "dd", 0
s_tag_address:    db "address", 0

; Named HTML entities
ent_amp:          db "amp", 0
ent_lt:           db "lt", 0
ent_gt:           db "gt", 0
ent_quot:         db "quot", 0
ent_apos:         db "apos", 0
ent_nbsp:         db "nbsp", 0
ent_mdash:        db "mdash", 0
ent_ndash:        db "ndash", 0
ent_copy:         db "copy", 0
ent_raquo:        db "raquo", 0
ent_laquo:        db "laquo", 0
ent_bull:         db "bull", 0
ent_middot:       db "middot", 0
ent_hellip:       db "hellip", 0
ent_lsquo:        db "lsquo", 0
ent_rsquo:        db "rsquo", 0
ent_ldquo:        db "ldquo", 0
ent_rdquo:        db "rdquo", 0
ent_rarr:         db "rarr", 0
ent_larr:         db "larr", 0
ent_uarr:         db "uarr", 0
ent_darr:         db "darr", 0
ent_trade:        db "trade", 0
ent_euro:         db "euro", 0

rep_amp:          db "&", 0
rep_lt:           db "<", 0
rep_gt:           db ">", 0
rep_quot:         db '"', 0
rep_apos:         db "'", 0
rep_nbsp:         db 0xC2, 0xA0, 0
rep_mdash:        db 0xE2, 0x80, 0x94, 0
rep_ndash:        db 0xE2, 0x80, 0x93, 0
rep_copy:         db 0xC2, 0xA9, 0
rep_raquo:        db 0xC2, 0xBB, 0
rep_laquo:        db 0xC2, 0xAB, 0
rep_bull:         db 0xE2, 0x80, 0xA2, 0
rep_middot:       db 0xC2, 0xB7, 0
rep_hellip:       db 0xE2, 0x80, 0xA6, 0
rep_lsquo:        db 0xE2, 0x80, 0x98, 0
rep_rsquo:        db 0xE2, 0x80, 0x99, 0
rep_ldquo:        db 0xE2, 0x80, 0x9C, 0
rep_rdquo:        db 0xE2, 0x80, 0x9D, 0
rep_rarr:         db 0xE2, 0x86, 0x92, 0
rep_larr:         db 0xE2, 0x86, 0x90, 0
rep_uarr:         db 0xE2, 0x86, 0x91, 0
rep_darr:         db 0xE2, 0x86, 0x93, 0
rep_trade:        db 0xE2, 0x84, 0xA2, 0
rep_euro:         db 0xE2, 0x82, 0xAC, 0

align 8
tag_name_table:
    dq tname_none, tname_html, tname_head, tname_title, tname_style, tname_script
    dq tname_body, tname_h1, tname_h2, tname_h3, tname_h4, tname_h5, tname_h6
    dq tname_p, tname_div, tname_section, tname_article, tname_main, tname_header
    dq tname_nav, tname_footer, tname_a, tname_ul, tname_ol, tname_li, tname_pre
    dq tname_code, tname_blockquote, tname_b, tname_i, tname_hr, tname_br
    dq tname_table, tname_tr, tname_th, tname_td, tname_img, tname_span
    dq tname_form, tname_input, tname_button, tname_label, tname_center, tname_link
    dq tname_canvas, tname_svg, tname_video, tname_object
    dq tname_details, tname_summary, tname_dialog, tname_template
    dq tname_select, tname_textarea, tname_picture, tname_source, tname_unknown
    dq tname_audio, tname_slot, tname_aside, tname_noscript

tag_name_lens:
    db 0, 4, 4, 5, 5, 6
    db 4, 2, 2, 2, 2, 2, 2
    db 1, 3, 7, 7, 4, 6
    db 3, 6, 1, 2, 2, 2, 3
    db 4, 10, 1, 1, 2, 2
    db 5, 2, 2, 2, 3, 4
    db 4, 5, 6, 5, 6, 4
    db 6, 3, 5, 6
    db 7, 7, 6, 8
    db 6, 8, 7, 6, 7
    db 5, 4, 5, 8

align 8
void_extra_ptrs:
    dq vname_meta, vname_link, vname_area, vname_base, vname_col
    dq vname_embed, vname_param, vname_source, vname_track, vname_wbr
void_extra_lens:
    db 4, 4, 4, 4, 3, 5, 5, 6, 5, 3
%define VOID_EXTRA_COUNT 10

; Entity table: {name_ptr, rep_ptr, name_len(byte), rep_len(byte), pad(6)} = 24 bytes
align 8
entity_table:
    dq ent_amp,    rep_amp
    db 3, 1, 0,0,0,0,0,0
    dq ent_lt,     rep_lt
    db 2, 1, 0,0,0,0,0,0
    dq ent_gt,     rep_gt
    db 2, 1, 0,0,0,0,0,0
    dq ent_quot,   rep_quot
    db 4, 1, 0,0,0,0,0,0
    dq ent_apos,   rep_apos
    db 4, 1, 0,0,0,0,0,0
    dq ent_nbsp,   rep_nbsp
    db 4, 2, 0,0,0,0,0,0
    dq ent_mdash,  rep_mdash
    db 5, 3, 0,0,0,0,0,0
    dq ent_ndash,  rep_ndash
    db 5, 3, 0,0,0,0,0,0
    dq ent_copy,   rep_copy
    db 4, 2, 0,0,0,0,0,0
    dq ent_raquo,  rep_raquo
    db 5, 2, 0,0,0,0,0,0
    dq ent_laquo,  rep_laquo
    db 5, 2, 0,0,0,0,0,0
    dq ent_bull,   rep_bull
    db 4, 3, 0,0,0,0,0,0
    dq ent_middot, rep_middot
    db 6, 2, 0,0,0,0,0,0
    dq ent_hellip, rep_hellip
    db 6, 3, 0,0,0,0,0,0
    dq ent_lsquo,  rep_lsquo
    db 5, 3, 0,0,0,0,0,0
    dq ent_rsquo,  rep_rsquo
    db 5, 3, 0,0,0,0,0,0
    dq ent_ldquo,  rep_ldquo
    db 5, 3, 0,0,0,0,0,0
    dq ent_rdquo,  rep_rdquo
    db 5, 3, 0,0,0,0,0,0
    dq ent_rarr,   rep_rarr
    db 4, 3, 0,0,0,0,0,0
    dq ent_larr,   rep_larr
    db 4, 3, 0,0,0,0,0,0
    dq ent_uarr,   rep_uarr
    db 4, 3, 0,0,0,0,0,0
    dq ent_darr,   rep_darr
    db 4, 3, 0,0,0,0,0,0
    dq ent_trade,  rep_trade
    db 5, 3, 0,0,0,0,0,0
    dq ent_euro,   rep_euro
    db 4, 3, 0,0,0,0,0,0
%define ENTITY_COUNT 24

; Compact case-sensitive Latin-1 named entity tables
l1_suf_grave:     db "grave"
l1_suf_acute:     db "acute"
l1_suf_circ:      db "circ"
l1_suf_tilde:     db "tilde"
l1_suf_uml:       db "uml"
l1_suf_ring:      db "ring"
l1_suf_cedil:     db "cedil"
l1_suf_slash:     db "slash"

; Packed special Latin-1 entities: db len, name_bytes..., out_byte (0 = end)
l1_special_ents:
    db 5, "szlig", 0xDF
    db 5, "AElig", 0xC6
    db 5, "aelig", 0xE6
    db 3, "reg",   0xAE
    db 3, "deg",   0xB0
    db 6, "plusmn",0xB1
    db 5, "times", 0xD7
    db 6, "divide",0xF7
    db 4, "euro",  0x80
    db 5, "pound", 0xA3
    db 3, "yen",   0xA5
    db 4, "sect",  0xA7
    db 5, "micro", 0xB5
    db 4, "cent",  0xA2
    db 4, "para",  0xB6
    db 5, "iexcl", 0xA1
    db 6, "iquest",0xBF
    db 3, "shy",   0x01         ; consume without emitting
    db 0

section .text

global dom_init, dom_reset, dom_free
global html_parse, html_parse_fragment
global dom_get_attr, dom_set_attr
global dom_get_by_id, dom_query_selector, dom_query_selector_all, dom_node_matches_simple
global dom_get_text_content, dom_set_text_content
global dom_set_inner_html, dom_get_outer_html
global dom_tag_name, dom_tag_from_name
global dom_create_node, dom_create_element, dom_append_child, dom_remove_child
global dom_attach_shadow, dom_get_shadow_root, dom_get_shadow_host
global base64_decode, data_uri_decode

; ============================================================================
; dom_init(rdi=doc_ptr) -> rax = 0 ok, -1 err
; ============================================================================
dom_init:
    push rbx
    mov rbx, rdi
    mov rsi, DOC_SIZE
    call mem_zero

    lea rdi, [rbx + DOC_ARENA]
    mov rsi, DOM_ARENA_CAP
    call arena_init
    test rax, rax
    js .fail

    mov rdi, DOM_MAX_NODES * NODE_SIZE
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rbx + DOC_NODES_PTR], rax
    mov dword [rbx + DOC_NODE_CAP], DOM_MAX_NODES

    mov rdi, DOM_MAX_ATTRS * ATTR_SIZE
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rbx + DOC_ATTRS_PTR], rax
    mov dword [rbx + DOC_ATTR_CAP], DOM_MAX_ATTRS

    mov rdi, DOM_MAX_IMAGES * IMG_SIZE
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rbx + DOC_IMAGES_PTR], rax
    mov dword [rbx + DOC_IMAGE_CAP], DOM_MAX_IMAGES

    mov rdi, DOM_MAX_CSS_RULES * 96
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rbx + DOC_CSS_RULES_PTR], rax
    mov dword [rbx + DOC_CSS_RULE_CAP], DOM_MAX_CSS_RULES

    mov dword [rbx + DOC_BODY_NODE], -1
    xor eax, eax
    pop rbx
    ret
.fail:
    mov rdi, rbx
    call dom_free
    mov rax, -1
    pop rbx
    ret

; ============================================================================
; dom_reset(rdi=doc_ptr)
; ============================================================================
dom_reset:
    push rbx
    push r12
    push r13
    mov rbx, rdi

    ; Free any loaded image pixel buffers
    mov r12, [rbx + DOC_IMAGES_PTR]
    test r12, r12
    jz .imgs_done
    mov r13d, [rbx + DOC_IMAGE_COUNT]
    xor ecx, ecx
.img_loop:
    cmp ecx, r13d
    jae .imgs_done
    push rcx
    imul rax, rcx, IMG_SIZE
    lea rcx, [r12 + rax]
    mov rdi, [rcx + IMG_PIXELS]
    mov rsi, [rcx + IMG_ALLOC_SIZE]
    test rdi, rdi
    jz .img_next
    push rcx
    call mem_free_pages
    pop rcx
    mov qword [rcx + IMG_PIXELS], 0
    mov qword [rcx + IMG_ALLOC_SIZE], 0
    mov dword [rcx + IMG_VALID], 0
.img_next:
    pop rcx
    inc ecx
    jmp .img_loop
.imgs_done:
    mov dword [rbx + DOC_NODE_COUNT], 0
    mov dword [rbx + DOC_ATTR_COUNT], 0
    mov dword [rbx + DOC_IMAGE_COUNT], 0
    mov dword [rbx + DOC_CSS_RULE_COUNT], 0
    mov dword [rbx + 152], 0    ; DOC_EXT_CSS_COUNT (reserved slot after shadow ptrs)
    mov qword [rbx + DOC_TITLE_PTR], 0
    mov dword [rbx + DOC_TITLE_LEN], 0
    mov dword [rbx + DOC_BODY_NODE], -1
    mov dword [rbx + DOC_DIRTY], 0
    mov qword [rbx + DOC_RAW_HTML_PTR], 0
    mov dword [rbx + DOC_RAW_HTML_LEN], 0

    mov rdi, [rbx + DOC_SHADOW_MAP_PTR]
    test rdi, rdi
    jz .no_smap
    mov rsi, DOM_MAX_NODES * 4
    call mem_free_pages
    mov qword [rbx + DOC_SHADOW_MAP_PTR], 0
.no_smap:
    mov rdi, [rbx + DOC_SHADOW_HOST_PTR]
    test rdi, rdi
    jz .no_shost
    mov rsi, DOM_MAX_NODES * 4
    call mem_free_pages
    mov qword [rbx + DOC_SHADOW_HOST_PTR], 0
.no_shost:

    lea rdi, [rbx + DOC_ARENA]
    call arena_reset

    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; dom_free(rdi=doc_ptr)
; ============================================================================
dom_free:
    push rbx
    mov rbx, rdi
    call dom_reset

    lea rdi, [rbx + DOC_ARENA]
    call arena_free

    mov rdi, [rbx + DOC_NODES_PTR]
    mov rsi, DOM_MAX_NODES * NODE_SIZE
    call mem_free_pages
    mov qword [rbx + DOC_NODES_PTR], 0

    mov rdi, [rbx + DOC_ATTRS_PTR]
    mov rsi, DOM_MAX_ATTRS * ATTR_SIZE
    call mem_free_pages
    mov qword [rbx + DOC_ATTRS_PTR], 0

    mov rdi, [rbx + DOC_IMAGES_PTR]
    mov rsi, DOM_MAX_IMAGES * IMG_SIZE
    call mem_free_pages
    mov qword [rbx + DOC_IMAGES_PTR], 0

    mov rdi, [rbx + DOC_CSS_RULES_PTR]
    mov rsi, DOM_MAX_CSS_RULES * 96
    call mem_free_pages
    mov qword [rbx + DOC_CSS_RULES_PTR], 0

    pop rbx
    ret

; ============================================================================
; dom_tag_name(rdi=tag_id) -> rax = static NUL-terminated lowercase string
; ============================================================================
dom_tag_name:
    cmp rdi, TAG_NOSCRIPT
    jbe .ok
    mov edi, TAG_UNKNOWN
.ok:
    lea rax, [rel tag_name_table]
    mov rax, [rax + rdi * 8]
    ret

; ============================================================================
; dom_tag_from_name(rdi=name_ptr, rsi=name_len) -> rax = TAG_*
; ============================================================================
dom_tag_from_name:
    push rbx
    push r12
    push r13
    push r14
    mov r12, rdi
    mov r13, rsi

    ; Loop TAG_HTML (1) .. TAG_NOSCRIPT (60), skipping TAG_UNKNOWN (56)
    mov ebx, 1
    lea r14, [rel tag_name_table]
.loop:
    cmp ebx, TAG_NOSCRIPT
    ja .check_aliases
    cmp ebx, TAG_UNKNOWN
    je .next
    lea rax, [rel tag_name_lens]
    movzx ecx, byte [rax + rbx]
    cmp rcx, r13
    jne .next
    mov rdi, r12
    mov rsi, [r14 + rbx * 8]
    mov rdx, r13
    call str_casecmp
    test rax, rax
    jz .found
.next:
    inc ebx
    jmp .loop
.found:
    mov eax, ebx
    jmp .ret

.check_aliases:
    ; strong -> TAG_B
    cmp r13, 6
    jne .chk_em
    mov rdi, r12
    lea rsi, [rel tname_strong]
    mov edx, 6
    call str_casecmp
    test rax, rax
    jnz .unknown
    mov eax, TAG_B
    jmp .ret
.chk_em:
    cmp r13, 2
    jne .unknown
    mov rdi, r12
    lea rsi, [rel tname_em]
    mov edx, 2
    call str_casecmp
    test rax, rax
    jnz .unknown
    mov eax, TAG_I
    jmp .ret
.unknown:
    mov eax, TAG_UNKNOWN
.ret:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: is_void_tag(rdi=name_ptr, rsi=name_len, rdx=tag_id) -> eax = 1/0
; ============================================================================
is_void_tag:
    cmp edx, TAG_BR
    je .yes
    cmp edx, TAG_HR
    je .yes
    cmp edx, TAG_IMG
    je .yes
    cmp edx, TAG_INPUT
    je .yes
    cmp edx, TAG_LINK
    je .yes
    cmp edx, TAG_SOURCE
    je .yes
    je .yes
    push rbx
    push r12
    push r13
    mov r12, rdi
    mov r13, rsi
    xor ebx, ebx
.loop:
    cmp ebx, VOID_EXTRA_COUNT
    jae .no
    lea rax, [rel void_extra_lens]
    movzx ecx, byte [rax + rbx]
    cmp rcx, r13
    jne .next
    lea rax, [rel void_extra_ptrs]
    mov rdi, r12
    mov rsi, [rax + rbx * 8]
    mov rdx, r13
    call str_casecmp
    test rax, rax
    jz .yes_pop
.next:
    inc ebx
    jmp .loop
.yes_pop:
    pop r13
    pop r12
    pop rbx
.yes:
    mov eax, 1
    ret
.no:
    pop r13
    pop r12
    pop rbx
    xor eax, eax
    ret

; ============================================================================
; Internal: dom_alloc_node(rdi=doc, rsi=type, rdx=tag_id, rcx=parent_idx) -> rax=idx or -1
; ============================================================================
dom_alloc_node:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                ; doc
    mov r12d, esi               ; type
    mov r13d, edx               ; tag_id
    mov r14d, ecx               ; parent_idx

    mov eax, [rbx + DOC_NODE_COUNT]
    cmp eax, [rbx + DOC_NODE_CAP]
    jae .full
    mov r15d, eax               ; new idx
    inc eax
    mov [rbx + DOC_NODE_COUNT], eax

    mov rdi, [rbx + DOC_NODES_PTR]
    mov eax, r15d
    shl rax, 7                  ; * NODE_SIZE (128)
    add rdi, rax
    push rdi
    mov rsi, NODE_SIZE
    call mem_zero
    pop rdi

    mov [rdi + NODE_TYPE], r12d
    mov [rdi + NODE_TAG_ID], r13d
    mov [rdi + NODE_PARENT], r14d
    mov dword [rdi + NODE_FIRST_CHILD], -1
    mov dword [rdi + NODE_LAST_CHILD], -1
    mov dword [rdi + NODE_NEXT_SIBLING], -1
    mov dword [rdi + NODE_FIRST_ATTR], -1
    mov dword [rdi + NODE_IMG_INDEX], -1
    mov dword [rdi + NODE_JS_CLICK_FN], -1
    mov byte [rdi + NODE_STYLE_SCALE], 1

    ; Link into parent if parent_idx >= 0
    test r14d, r14d
    js .done
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r14d
    shl rcx, 7
    lea rcx, [rax + rcx]        ; parent node ptr
    mov edx, [rcx + NODE_LAST_CHILD]
    test edx, edx
    js .first_child
    movsxd rdx, edx
    shl rdx, 7
    mov [rax + rdx + NODE_NEXT_SIBLING], r15d
    mov [rcx + NODE_LAST_CHILD], r15d
    jmp .done
.first_child:
    mov [rcx + NODE_FIRST_CHILD], r15d
    mov [rcx + NODE_LAST_CHILD], r15d
.done:
    mov eax, r15d
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.full:
    mov rax, -1
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: emit_codepoint(eax=cp, rdi=dst, rcx=out_pos, r8=out_cap) -> rcx=new_pos
; Encodes full Unicode codepoints (U+0000..U+10FFFF) as proper UTF-8 bytes!
; ============================================================================
emit_codepoint:
    cmp eax, 0x80
    jae .utf8_mb
    cmp eax, 32
    jae .emit1
    cmp eax, 9
    je .emit1
    cmp eax, 10
    je .emit1
    cmp eax, 13
    je .emit1
    ret
.emit1:
    cmp rcx, r8
    jae .ret
    mov [rdi + rcx], al
    inc rcx
    ret
.utf8_mb:
    cmp eax, 0xAD               ; soft hyphen: skip cleanly
    je .ret
    cmp eax, 0x7FF
    ja .utf8_3
    ; 2-byte UTF-8: 110xxxxx 10xxxxxx
    lea rdx, [rcx + 2]
    cmp rdx, r8
    ja .ret
    mov edx, eax
    shr edx, 6
    or edx, 0xC0
    mov [rdi + rcx], dl
    mov edx, eax
    and edx, 0x3F
    or edx, 0x80
    mov [rdi + rcx + 1], dl
    add rcx, 2
    ret
.utf8_3:
    cmp eax, 0xFFFF
    ja .utf8_4
    ; Reject UTF-16 surrogates (0xD800..0xDFFF)
    cmp eax, 0xD800
    jb .u3_ok
    cmp eax, 0xDFFF
    jbe .ret
.u3_ok:
    ; 3-byte UTF-8: 1110xxxx 10xxxxxx 10xxxxxx
    lea rdx, [rcx + 3]
    cmp rdx, r8
    ja .ret
    mov edx, eax
    shr edx, 12
    or edx, 0xE0
    mov [rdi + rcx], dl
    mov edx, eax
    shr edx, 6
    and edx, 0x3F
    or edx, 0x80
    mov [rdi + rcx + 1], dl
    mov edx, eax
    and edx, 0x3F
    or edx, 0x80
    mov [rdi + rcx + 2], dl
    add rcx, 3
    ret
.utf8_4:
    cmp eax, 0x10FFFF
    ja .ret
    ; 4-byte UTF-8: 11110xxx 10xxxxxx 10xxxxxx 10xxxxxx
    lea rdx, [rcx + 4]
    cmp rdx, r8
    ja .ret
    mov edx, eax
    shr edx, 18
    or edx, 0xF0
    mov [rdi + rcx], dl
    mov edx, eax
    shr edx, 12
    and edx, 0x3F
    or edx, 0x80
    mov [rdi + rcx + 1], dl
    mov edx, eax
    shr edx, 6
    and edx, 0x3F
    or edx, 0x80
    mov [rdi + rcx + 2], dl
    mov edx, eax
    and edx, 0x3F
    or edx, 0x80
    mov [rdi + rcx + 3], dl
    add rcx, 4
.ret:
    ret

; ============================================================================
; Internal: decode_latin1_entity(rdi=body_ptr, rsi=body_len) -> eax = byte or 0
; Case-sensitive lookup for Latin-1 named HTML entities (&aacute;..&uuml;,
; &Aacute;..&Uuml;, &ntilde;, &ccedil;, &szlig;, &deg;, &euro;, etc.).
; Returns 0x01 for &shy; (consume silently), 0 if unrecognized.
; ============================================================================
decode_latin1_entity:
    push rbx
    push r12
    push r13
    mov r12, rdi
    mov r13, rsi

    ; 1) Check compact special entity table
    lea rbx, [rel l1_special_ents]
.sp_loop:
    movzx eax, byte [rbx]
    test eax, eax
    jz .chk_accented
    cmp rax, r13
    jne .sp_next
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rbx + 1]
    mov rcx, rax
    call str_eq
    test eax, eax
    jz .sp_next
    movzx ecx, byte [rbx]
    movzx eax, byte [rbx + rcx + 1]
    jmp .done
.sp_next:
    movzx eax, byte [rbx]
    lea rbx, [rbx + rax + 2]
    jmp .sp_loop

.chk_accented:
    ; Accented letters have length 4..6: [letter] + suffix
    cmp r13, 4
    jb .none
    cmp r13, 6
    ja .none
    movzx ebx, byte [r12]       ; first char (case-sensitive!)
    xor edx, edx                ; upper_sub = 0 for lowercase, 0x20 for uppercase
    cmp bl, 'A'
    jb .none
    cmp bl, 'Z'
    ja .chk_lower
    or bl, 32                   ; normalize to lowercase letter
    mov edx, 0x20
    jmp .match_suf
.chk_lower:
    cmp bl, 'a'
    jb .none
    cmp bl, 'z'
    ja .none

.match_suf:
    push rdx                    ; save upper_sub
    lea rdi, [r12 + 1]
    lea rsi, [r13 - 1]

    cmp rsi, 5
    je .len5
    cmp rsi, 4
    je .len4
    ; len == 3: "uml"
    lea rdx, [rel l1_suf_uml]
    mov ecx, 3
    call str_eq
    pop rdx
    test eax, eax
    jz .none
    cmp bl, 'a'
    je .u_a
    cmp bl, 'e'
    je .u_e
    cmp bl, 'i'
    je .u_i
    cmp bl, 'o'
    je .u_o
    cmp bl, 'u'
    je .u_u
    cmp bl, 'y'
    jne .none
    test edx, edx
    jnz .none                   ; no uppercase Y-umlaut in Latin-1
    mov eax, 0xFF
    jmp .done
.u_a: mov eax, 0xE4
    jmp .apply_case
.u_e: mov eax, 0xEB
    jmp .apply_case
.u_i: mov eax, 0xEF
    jmp .apply_case
.u_o: mov eax, 0xF6
    jmp .apply_case
.u_u: mov eax, 0xFC
    jmp .apply_case

.len4:
    ; "circ" or "ring"
    push rdi
    lea rdx, [rel l1_suf_circ]
    mov ecx, 4
    call str_eq
    pop rdi
    test eax, eax
    jnz .is_circ
    lea rdx, [rel l1_suf_ring]
    mov esi, 4
    mov ecx, 4
    call str_eq
    pop rdx
    test eax, eax
    jz .none
    cmp bl, 'a'
    jne .none
    mov eax, 0xE5
    jmp .apply_case
.is_circ:
    pop rdx
    cmp bl, 'a'
    je .c_a
    cmp bl, 'e'
    je .c_e
    cmp bl, 'i'
    je .c_i
    cmp bl, 'o'
    je .c_o
    cmp bl, 'u'
    je .c_u
    jmp .none
.c_a: mov eax, 0xE2
    jmp .apply_case
.c_e: mov eax, 0xEA
    jmp .apply_case
.c_i: mov eax, 0xEE
    jmp .apply_case
.c_o: mov eax, 0xF4
    jmp .apply_case
.c_u: mov eax, 0xFB
    jmp .apply_case

.len5:
    ; "grave", "acute", "tilde", "cedil", "slash"
    push rdi
    lea rdx, [rel l1_suf_acute]
    mov ecx, 5
    call str_eq
    pop rdi
    test eax, eax
    jnz .is_acute
    push rdi
    mov esi, 5
    lea rdx, [rel l1_suf_grave]
    mov ecx, 5
    call str_eq
    pop rdi
    test eax, eax
    jnz .is_grave
    push rdi
    mov esi, 5
    lea rdx, [rel l1_suf_tilde]
    mov ecx, 5
    call str_eq
    pop rdi
    test eax, eax
    jnz .is_tilde
    push rdi
    mov esi, 5
    lea rdx, [rel l1_suf_cedil]
    mov ecx, 5
    call str_eq
    pop rdi
    test eax, eax
    jnz .is_cedil
    mov esi, 5
    lea rdx, [rel l1_suf_slash]
    mov ecx, 5
    call str_eq
    pop rdx
    test eax, eax
    jz .none
    cmp bl, 'o'
    jne .none
    mov eax, 0xF8
    jmp .apply_case

.is_cedil:
    pop rdx
    cmp bl, 'c'
    jne .none
    mov eax, 0xE7
    jmp .apply_case

.is_tilde:
    pop rdx
    cmp bl, 'a'
    je .t_a
    cmp bl, 'n'
    je .t_n
    cmp bl, 'o'
    je .t_o
    jmp .none
.t_a: mov eax, 0xE3
    jmp .apply_case
.t_n: mov eax, 0xF1
    jmp .apply_case
.t_o: mov eax, 0xF5
    jmp .apply_case

.is_grave:
    pop rdx
    cmp bl, 'a'
    je .g_a
    cmp bl, 'e'
    je .g_e
    cmp bl, 'i'
    je .g_i
    cmp bl, 'o'
    je .g_o
    cmp bl, 'u'
    je .g_u
    jmp .none
.g_a: mov eax, 0xE0
    jmp .apply_case
.g_e: mov eax, 0xE8
    jmp .apply_case
.g_i: mov eax, 0xEC
    jmp .apply_case
.g_o: mov eax, 0xF2
    jmp .apply_case
.g_u: mov eax, 0xF9
    jmp .apply_case

.is_acute:
    pop rdx
    cmp bl, 'a'
    je .a_a
    cmp bl, 'e'
    je .a_e
    cmp bl, 'i'
    je .a_i
    cmp bl, 'o'
    je .a_o
    cmp bl, 'u'
    je .a_u
    cmp bl, 'y'
    je .a_y
    jmp .none
.a_a: mov eax, 0xE1
    jmp .apply_case
.a_e: mov eax, 0xE9
    jmp .apply_case
.a_i: mov eax, 0xED
    jmp .apply_case
.a_o: mov eax, 0xF3
    jmp .apply_case
.a_u: mov eax, 0xFA
    jmp .apply_case
.a_y: mov eax, 0xFD

.apply_case:
    sub eax, edx
    jmp .done
.none:
    xor eax, eax
.done:
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: html_scan_lt(rdi=buf, rsi=pos, rdx=len) -> rax=new_pos
; Internal: html_scan_byte(rdi=buf, rsi=pos, rdx=len, cl=target) -> rax=new_pos
; SSE2 fast delimiter scanner: skips 16 bytes/iter, safe scalar tail at EOF.
; Preserves rdi, rsi, rdx, rcx, r10, r11, and all callee-saved registers.
; ============================================================================
html_scan_lt:
    mov cl, '<'
html_scan_byte:
    mov rax, rsi
    movzx r9d, cl
    imul r9d, 0x01010101
    movd xmm1, r9d
    pshufd xmm1, xmm1, 0

    cmp rdx, 16
    jb .scalar
    lea r8, [rdx - 16]
.vec_loop:
    cmp rax, r8
    ja .scalar
    movdqu xmm0, [rdi + rax]
    pcmpeqb xmm0, xmm1
    pmovmskb r9d, xmm0
    test r9d, r9d
    jnz .found
    add rax, 16
    jmp .vec_loop
.found:
    bsf r9d, r9d
    add rax, r9
    ret

.scalar:
    cmp rax, rdx
    jae .done
    cmp byte [rdi + rax], cl
    je .done
    inc rax
    jmp .scalar
.done:
    ret

; ============================================================================
; Internal: html_decode_arena(rdi=doc, rsi=src, rdx=src_len, rcx=out_len_ptr) -> rax=dst_ptr
; Decodes HTML entities and UTF-8 punctuation directly into DOC_ARENA (NUL-terminated).
; SSE2 fast-path copies 16-byte chunks directly when free of '&' and bytes >= 0x80.
; ============================================================================
html_decode_arena:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24                 ; [rsp]=out_len_ptr, [rsp+8]=tmp_num
    mov [rsp], rcx
    mov rbx, rdi                ; doc
    mov r12, rsi                ; src
    mov r13, rdx                ; src_len

    mov r14, [rbx + DOC_ARENA + ARENA_BASE]
    mov rax, [rbx + DOC_ARENA + ARENA_USED]
    mov r8, [rbx + DOC_ARENA + ARENA_CAP]
    sub r8, rax
    cmp r8, 16
    jb .oom
    sub r8, 1                   ; leave room for NUL
    add r14, rax                ; dst = arena_base + used
    xor r15, r15                ; in_idx
    xor rcx, rcx                ; out_idx

.reload_vec:
    movdqa xmm1, [rel vec_amp16]
.loop:
    lea rax, [r15 + 16]
    cmp rax, r13
    ja .scalar_tail
    lea rax, [rcx + 16]
    cmp rax, r8
    ja .scalar_tail
    movdqu xmm0, [r12 + r15]
    pmovmskb eax, xmm0          ; bit i = 1 iff byte >= 0x80 (UTF-8)
    movdqa xmm2, xmm0
    pcmpeqb xmm2, xmm1          ; 0xFF where byte == '&'
    pmovmskb edx, xmm2
    or eax, edx
    jnz .vec_hit
    movdqu [r14 + rcx], xmm0
    add r15, 16
    add rcx, 16
    jmp .loop

.vec_hit:
    movdqu [r14 + rcx], xmm0    ; safe: rcx + 16 <= r8
    bsf eax, eax
    add r15, rax
    add rcx, rax
    jmp .scalar_one

.scalar_tail:
    cmp r15, r13
    jae .done
.scalar_one:
    movzx eax, byte [r12 + r15]
    cmp al, '&'
    je .try_entity
    cmp al, 0x80
    jae .utf8
    ; Plain ASCII
    cmp rcx, r8
    jae .st_adv
    mov [r14 + rcx], al
    inc rcx
.st_adv:
    inc r15
    jmp .scalar_tail

.adv1:
    inc r15
    jmp .reload_vec

.utf8:
    ; Preserve full UTF-8 multi-byte sequences (1/2/3/4-byte) + graceful ISO-8859-1 fallback!
    cmp al, 0xC2
    jb .iso_fallback
    cmp al, 0xDF
    jbe .u2
    cmp al, 0xEF
    jbe .u3
    cmp al, 0xF4
    jbe .u4
    jmp .iso_fallback
.u2:
    lea rdx, [r15 + 1]
    cmp rdx, r13
    jae .iso_fallback
    movzx edx, byte [r12 + r15 + 1]
    mov r9d, edx
    and r9d, 0xC0
    cmp r9d, 0x80
    jne .iso_fallback
    and eax, 0x1F
    shl eax, 6
    and edx, 0x3F
    or eax, edx
    add r15, 2
    mov rdi, r14
    call emit_codepoint
    jmp .reload_vec
.u3:
    lea rdx, [r15 + 2]
    cmp rdx, r13
    jae .iso_fallback
    movzx edx, byte [r12 + r15 + 1]
    mov r9d, edx
    and r9d, 0xC0
    cmp r9d, 0x80
    jne .iso_fallback
    movzx r10d, byte [r12 + r15 + 2]
    mov r9d, r10d
    and r9d, 0xC0
    cmp r9d, 0x80
    jne .iso_fallback
    and eax, 0x0F
    shl eax, 12
    and edx, 0x3F
    shl edx, 6
    and r10d, 0x3F
    or eax, edx
    or eax, r10d
    cmp eax, 0x800
    jb .iso_fallback
    add r15, 3
    mov rdi, r14
    call emit_codepoint
    jmp .reload_vec
.u4:
    lea rdx, [r15 + 3]
    cmp rdx, r13
    jae .iso_fallback
    movzx edx, byte [r12 + r15 + 1]
    mov r9d, edx
    and r9d, 0xC0
    cmp r9d, 0x80
    jne .iso_fallback
    movzx r10d, byte [r12 + r15 + 2]
    mov r9d, r10d
    and r9d, 0xC0
    cmp r9d, 0x80
    jne .iso_fallback
    movzx r11d, byte [r12 + r15 + 3]
    mov r9d, r11d
    and r9d, 0xC0
    cmp r9d, 0x80
    jne .iso_fallback
    and eax, 0x07
    shl eax, 18
    and edx, 0x3F
    shl edx, 12
    and r10d, 0x3F
    shl r10d, 6
    and r11d, 0x3F
    or eax, edx
    or eax, r10d
    or eax, r11d
    cmp eax, 0x10000
    jb .iso_fallback
    cmp eax, 0x10FFFF
    ja .iso_fallback
    add r15, 4
    mov rdi, r14
    call emit_codepoint
    jmp .reload_vec

.iso_fallback:
    ; Legacy ISO-8859-1 / CP1252 raw byte -> convert cleanly to UTF-8!
    movzx eax, byte [r12 + r15]
    inc r15
    cmp eax, 0xA0
    jae .iso_emit
    cmp eax, 0x80
    je .iso_euro
    cmp eax, 0x95
    je .iso_bull
    cmp eax, 0x96
    je .iso_ndash
    cmp eax, 0x97
    je .iso_mdash
    jmp .reload_vec
.iso_euro:  mov eax, 0x20AC
    jmp .iso_emit
.iso_bull:  mov eax, 0x2022
    jmp .iso_emit
.iso_ndash: mov eax, 0x2013
    jmp .iso_emit
.iso_mdash: mov eax, 0x2014
.iso_emit:
    mov rdi, r14
    call emit_codepoint
    jmp .reload_vec

.try_entity:
    ; Find ';' within 10 bytes after '&'
    lea r9, [r15 + 1]
    lea r10, [r15 + 12]
    cmp r10, r13
    cmova r10, r13
.find_semi:
    cmp r9, r10
    jae .lit_amp
    cmp byte [r12 + r9], ';'
    je .got_semi
    cmp byte [r12 + r9], '&'
    je .lit_amp
    inc r9
    jmp .find_semi

.got_semi:
    ; Entity body is r12[r15+1 .. r9)
    mov r10, r9
    sub r10, r15
    dec r10                     ; body_len
    test r10, r10
    jz .lit_amp
    lea r11, [r12 + r15 + 1]    ; body_ptr
    cmp byte [r11], '#'
    je .num_entity

    ; Named entity lookup
    push rcx
    push r8
    push r9
    push r10
    push r11
    xor edx, edx                ; i = 0
.ent_loop:
    cmp edx, ENTITY_COUNT
    jae .ent_miss
    imul rax, rdx, 24
    lea rdi, [rel entity_table]
    add rdi, rax
    movzx eax, byte [rdi + 16]  ; name_len
    cmp rax, r10
    jne .ent_next
    push rdx
    push rdi
    mov rdi, [rdi]              ; entity name ptr
    mov rsi, r11                ; body ptr
    mov rdx, r10
    call str_casecmp
    pop rdi
    pop rdx
    test rax, rax
    jz .ent_hit
.ent_next:
    inc edx
    jmp .ent_loop

.ent_hit:
    mov rsi, [rdi + 8]          ; rep_ptr
    movzx edx, byte [rdi + 17]  ; rep_len
    pop r11
    pop r10
    pop r9
    pop r8
    pop rcx
    ; Copy rep_len bytes
    xor eax, eax
.ent_copy:
    cmp eax, edx
    jae .ent_done
    cmp rcx, r8
    jae .ent_done
    mov r11b, [rsi + rax]
    mov [r14 + rcx], r11b
    inc rcx
    inc eax
    jmp .ent_copy
.ent_done:
    lea r15, [r9 + 1]           ; past ';'
    jmp .reload_vec

.ent_miss:
    pop r11
    pop r10
    pop r9
    pop r8
    pop rcx
    ; Try case-sensitive Latin-1 named entity decoder
    push rcx
    push r8
    push r9
    mov rdi, r11
    mov rsi, r10
    call decode_latin1_entity
    pop r9
    pop r8
    pop rcx
    test eax, eax
    jz .lit_amp
    cmp al, 1                   ; &shy;: consume without emitting
    je .ent_done
    ; Map CP1252 euro 0x80 -> U+20AC, Latin-1 0xA0..0xFF -> UTF-8 via emit_codepoint
    cmp eax, 0x80
    jne .l1_emit
    mov eax, 0x20AC
.l1_emit:
    mov rdi, r14
    call emit_codepoint
    jmp .ent_done

.num_entity:
    cmp r10, 2
    jb .lit_amp
    push rcx
    push r8
    push r9
    movzx eax, byte [r11 + 1]
    cmp al, 'x'
    je .hex_ent
    cmp al, 'X'
    je .hex_ent
    ; Decimal
    lea rdi, [r11 + 1]
    lea rsi, [r10 - 1]
    lea rdx, [rsp + 24 + 8]     ; tmp_num (3 pushes = 24)
    call dec_to_i64
    jmp .num_done
.hex_ent:
    cmp r10, 3
    jb .num_bad
    lea rdi, [r11 + 2]
    lea rsi, [r10 - 2]
    lea rdx, [rsp + 24 + 8]
    call hex_to_u64
.num_done:
    pop r9
    pop r8
    pop rcx
    test rax, rax
    jz .lit_amp
    mov rax, [rsp + 8]          ; codepoint
    mov rdi, r14
    call emit_codepoint
    lea r15, [r9 + 1]
    jmp .reload_vec
.num_bad:
    pop r9
    pop r8
    pop rcx

.lit_amp:
    cmp rcx, r8
    jae .adv1
    mov byte [r14 + rcx], '&'
    inc rcx
    jmp .adv1

.done:
    mov byte [r14 + rcx], 0
    lea rax, [rcx + 1]
    add [rbx + DOC_ARENA + ARENA_USED], rax
    mov rdx, [rsp]
    test rdx, rdx
    jz .ret_ok
    mov [rdx], rcx
.ret_ok:
    mov rax, r14
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.oom:
    mov rdx, [rsp]
    test rdx, rdx
    jz .oom2
    mov qword [rdx], 0
.oom2:
    xor eax, eax
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; dom_get_attr(rdi=doc, rsi=node_idx, rdx=name, rcx=name_len, r8=out_vp, r9=out_vl) -> rax=1/0
; ============================================================================
dom_get_attr:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                ; doc
    mov r12, rdx                ; name_ptr
    mov r13, rcx                ; name_len
    mov r14, r8                 ; out_val_ptr_ptr
    mov r15, r9                 ; out_val_len_ptr

    test esi, esi
    js .not_found
    cmp esi, [rbx + DOC_NODE_COUNT]
    jae .not_found

    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rsi, esi
    shl rsi, 7
    mov eax, [rax + rsi + NODE_FIRST_ATTR]
.loop:
    test eax, eax
    js .not_found
    mov rcx, [rbx + DOC_ATTRS_PTR]
    movsxd rdx, eax
    shl rdx, 5                  ; * ATTR_SIZE (32)
    add rcx, rdx
    push rcx
    mov rdi, [rcx + ATTR_NAME_PTR]
    mov esi, [rcx + ATTR_NAME_LEN]
    mov rdx, r12
    mov rcx, r13
    call str_eq_ci
    pop rcx
    test eax, eax
    jnz .found
    mov eax, [rcx + ATTR_NEXT]
    jmp .loop

.found:
    test r14, r14
    jz .no_vp
    mov rax, [rcx + ATTR_VAL_PTR]
    mov [r14], rax
.no_vp:
    test r15, r15
    jz .no_vl
    mov eax, [rcx + ATTR_VAL_LEN]
    mov [r15], rax
.no_vl:
    mov eax, 1
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.not_found:
    xor eax, eax
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; dom_set_attr(rdi=doc, rsi=node_idx, rdx=name, rcx=name_len, r8=val, r9=val_len) -> rax=0/-1
; ============================================================================
dom_set_attr:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24                 ; [rsp]=node_idx, [rsp+8]=val_copy, [rsp+16]=val_len
    mov rbx, rdi                ; doc
    mov [rsp], rsi              ; node_idx
    mov r12, rdx                ; name_ptr
    mov r13, rcx                ; name_len
    mov r14, r8                 ; val_ptr
    mov r15, r9                 ; val_len
    mov [rsp + 16], r15

    test esi, esi
    js .err
    cmp esi, [rbx + DOC_NODE_COUNT]
    jae .err

    ; Duplicate value into arena
    lea rdi, [rbx + DOC_ARENA]
    mov rsi, r14
    mov rdx, r15
    call arena_strdup
    test rax, rax
    jz .err
    mov [rsp + 8], rax

    ; Search existing attributes for CI match
    mov rax, [rbx + DOC_NODES_PTR]
    mov rsi, [rsp]
    shl rsi, 7
    lea r14, [rax + rsi]        ; node_ptr
    mov eax, [r14 + NODE_FIRST_ATTR]
.search:
    test eax, eax
    js .alloc_new
    mov rcx, [rbx + DOC_ATTRS_PTR]
    movsxd rdx, eax
    shl rdx, 5
    add rcx, rdx
    push rcx
    mov rdi, [rcx + ATTR_NAME_PTR]
    mov esi, [rcx + ATTR_NAME_LEN]
    mov rdx, r12
    mov rcx, r13
    call str_eq_ci
    pop rcx
    test eax, eax
    jnz .update
    mov eax, [rcx + ATTR_NEXT]
    jmp .search

.update:
    mov rax, [rsp + 8]
    mov [rcx + ATTR_VAL_PTR], rax
    mov eax, [rsp + 16]
    mov [rcx + ATTR_VAL_LEN], eax
    xor eax, eax
    jmp .ret

.alloc_new:
    mov eax, [rbx + DOC_ATTR_COUNT]
    cmp eax, [rbx + DOC_ATTR_CAP]
    jae .err
    mov r15d, eax               ; new attr idx
    inc eax
    mov [rbx + DOC_ATTR_COUNT], eax

    lea rdi, [rbx + DOC_ARENA]
    mov rsi, r12
    mov rdx, r13
    call arena_strdup
    test rax, rax
    jz .err

    mov rcx, [rbx + DOC_ATTRS_PTR]
    movsxd rdx, r15d
    shl rdx, 5
    add rcx, rdx
    mov [rcx + ATTR_NAME_PTR], rax
    mov [rcx + ATTR_NAME_LEN], r13d
    mov rax, [rsp + 8]
    mov [rcx + ATTR_VAL_PTR], rax
    mov eax, [rsp + 16]
    mov [rcx + ATTR_VAL_LEN], eax
    mov eax, [r14 + NODE_FIRST_ATTR]
    mov [rcx + ATTR_NEXT], eax
    mov [r14 + NODE_FIRST_ATTR], r15d
    xor eax, eax
    jmp .ret

.err:
    mov rax, -1
.ret:
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: html_parse_into(rdi=doc, rsi=root_idx, rdx=html_ptr, rcx=html_len) -> rax=0
; Core HTML5 tokenizer + tree builder.
; ============================================================================
; Stack frame layout:
;   [rbp - 1024 .. rbp - 1]: open element stack (256 dwords)
;   [rbp - 1032]: doc_ptr
;   [rbp - 1040]: html_ptr
;   [rbp - 1048]: html_len
;   [rbp - 1056]: stack_depth (sp)
;   [rbp - 1064]: tmp1 / attr_name_ptr
;   [rbp - 1072]: tmp2 / attr_name_len
;   [rbp - 1080]: tmp3 / tag_name_ptr
;   [rbp - 1088]: tmp4 / tag_name_len
;   [rbp - 1096]: cur_node_idx
;   [rbp - 1104]: self_closing
;   [rbp - 1112]: decoded_len
;   [rbp - 1120]: tmp_val_ptr
;   [rbp - 1128]: tmp_val_len
%define HP_STACK_OFF   1024
%define HP_DOC         1032
%define HP_HTML        1040
%define HP_LEN         1048
%define HP_SP          1056
%define HP_ANAME_PTR   1064
%define HP_ANAME_LEN   1072
%define HP_TNAME_PTR   1080
%define HP_TNAME_LEN   1088
%define HP_NEW_NODE    1096
%define HP_SELF_CLOSE  1104
%define HP_DEC_LEN     1112
%define HP_TMP_VP      1120
%define HP_TMP_VL      1128
%define HP_DOCMODE     1136     ; 1 = whole-document parse (tree construction adds html/head/body)
%define HP_HTMLN       1144     ; node idx of <html> or -1
%define HP_HEADN       1152     ; node idx of <head> or -1
%define HP_FRAME       1168

html_parse_into:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, HP_FRAME

    mov [rbp - HP_DOC], rdi
    mov [rbp - HP_HTML], rdx
    mov [rbp - HP_LEN], rcx
    mov [rbp - HP_STACK_OFF], esi   ; stack[0] = root_idx
    mov qword [rbp - HP_SP], 1
    xor eax, eax
    test esi, esi
    sete al
    mov [rbp - HP_DOCMODE], rax
    mov qword [rbp - HP_HTMLN], -1
    mov qword [rbp - HP_HEADN], -1

    mov r12, rdx                ; html_ptr
    mov r13, rcx                ; html_len
    xor r14, r14                ; pos = 0

.main_loop:
    cmp r14, r13
    jae .done
    movzx eax, byte [r12 + r14]
    cmp al, '<'
    je .handle_lt

    ; Scan text until next '<' or EOF (SSE2 fast-path)
    mov r15, r14                ; text_start
    inc r14
    mov rdi, r12
    mov rsi, r14
    mov rdx, r13
    call html_scan_lt
    mov r14, rax

.emit_text:
    mov rdx, r14
    sub rdx, r15                ; text_len
    mov rdi, [rbp - HP_DOC]
    lea rsi, [r12 + r15]
    lea rcx, [rbp - HP_DEC_LEN]
    call html_decode_arena
    test rax, rax
    jz .main_loop
    mov rcx, [rbp - HP_DEC_LEN]
    test rcx, rcx
    jz .main_loop
    mov rbx, rax                ; decoded_ptr

    ; Document parse, body not started, insertion point is root/html/head:
    ; blank text is dropped (kept in head); other text starts the body.
    cmp qword [rbp - HP_DOCMODE], 0
    je .tx_go
    mov rax, [rbp - HP_DOC]
    cmp dword [rax + DOC_BODY_NODE], -1
    jne .tx_go
    call .hp_top_tag
    mov r8d, eax
    cmp r8d, TAG_HEAD
    je .tx_struct
    cmp r8d, TAG_HTML
    je .tx_struct
    cmp qword [rbp - HP_SP], 1
    jne .tx_go
.tx_struct:
    mov rcx, [rbp - HP_DEC_LEN]
    mov rsi, rbx
.tx_ws:
    test rcx, rcx
    jz .tx_blank
    cmp byte [rsi], ' '
    ja .tx_real
    inc rsi
    dec rcx
    jmp .tx_ws
.tx_blank:
    cmp r8d, TAG_HEAD
    je .tx_go
    jmp .main_loop
.tx_real:
    call .hp_open_body
.tx_go:
    ; Get current parent = stack[sp - 1]
    mov rax, [rbp - HP_SP]
    dec rax
    mov ecx, [rbp - HP_STACK_OFF + rax * 4]
    mov rdi, [rbp - HP_DOC]
    mov esi, NODE_TEXT
    xor edx, edx
    call dom_alloc_node
    test rax, rax
    js .main_loop

    ; Store decoded text ptr & len in new text node
    mov rdi, [rbp - HP_DOC]
    mov rdx, [rdi + DOC_NODES_PTR]
    shl rax, 7
    mov [rdx + rax + NODE_TEXT_PTR], rbx
    mov ecx, [rbp - HP_DEC_LEN]
    mov [rdx + rax + NODE_TEXT_LEN], ecx

    ; If current parent is TAG_TITLE and DOC_TITLE_LEN == 0, capture title
    mov rax, [rbp - HP_SP]
    dec rax
    mov eax, [rbp - HP_STACK_OFF + rax * 4]
    shl rax, 7
    cmp dword [rdx + rax + NODE_TAG_ID], TAG_TITLE
    jne .main_loop
    cmp dword [rdi + DOC_TITLE_LEN], 0
    jne .main_loop
    ; Trim leading/trailing whitespace on title
    mov rsi, rbx
    mov ecx, [rbp - HP_DEC_LEN]
.t_ltrim:
    test ecx, ecx
    jz .main_loop
    movzx eax, byte [rsi]
    cmp al, ' '
    jbe .t_linc
    jmp .t_rtrim
.t_linc:
    inc rsi
    dec ecx
    jmp .t_ltrim
.t_rtrim:
    test ecx, ecx
    jz .main_loop
    movzx eax, byte [rsi + rcx - 1]
    cmp al, ' '
    jbe .t_rdec
    jmp .t_set
.t_rdec:
    dec ecx
    jmp .t_rtrim
.t_set:
    mov [rdi + DOC_TITLE_PTR], rsi
    mov [rdi + DOC_TITLE_LEN], ecx
    jmp .main_loop

.handle_lt:
    lea rax, [r14 + 1]
    cmp rax, r13
    jae .done
    movzx eax, byte [r12 + r14 + 1]

    ; Comment or declaration: <! ...>
    cmp al, '!'
    je .handle_bang
    ; Processing instruction: <? ...>
    cmp al, '?'
    je .skip_to_gt
    ; Closing tag: </ ...>
    cmp al, '/'
    je .handle_close

    ; Opening tag must start with ASCII letter
    mov ecx, eax
    or ecx, 32
    cmp cl, 'a'
    jb .literal_lt
    cmp cl, 'z'
    ja .literal_lt
    jmp .handle_open

.literal_lt:
    ; Treat stray '<' as 1-char text
    mov r15, r14
    inc r14
    jmp .emit_text

.handle_bang:
    ; Check "<!--"
    lea rax, [r14 + 4]
    cmp rax, r13
    ja .skip_to_gt
    cmp byte [r12 + r14 + 2], '-'
    jne .skip_to_gt
    cmp byte [r12 + r14 + 3], '-'
    jne .skip_to_gt
    ; Scan until "-->" using SSE2 scan for '-'
    add r14, 4
.scan_comment:
    lea rax, [r14 + 2]
    cmp rax, r13
    jae .eof_comment
    mov rdi, r12
    mov rsi, r14
    mov rdx, r13
    mov cl, '-'
    call html_scan_byte
    mov r14, rax
    lea rax, [r14 + 2]
    cmp rax, r13
    jae .eof_comment
    cmp byte [r12 + r14 + 1], '-'
    jne .sc_inc
    cmp byte [r12 + r14 + 2], '>'
    jne .sc_inc
    add r14, 3
    jmp .main_loop
.sc_inc:
    inc r14
    jmp .scan_comment
.eof_comment:
    mov r14, r13
    jmp .done

.skip_to_gt:
    inc r14
    mov rdi, r12
    mov rsi, r14
    mov rdx, r13
    mov cl, '>'
    call html_scan_byte
    mov r14, rax
    cmp r14, r13
    jae .done
    inc r14
    jmp .main_loop

.handle_close:
    add r14, 2                  ; skip "</"
.cl_ws:
    cmp r14, r13
    jae .done
    cmp byte [r12 + r14], ' '
    jbe .cl_ws_inc
    jmp .cl_name
.cl_ws_inc:
    inc r14
    jmp .cl_ws
.cl_name:
    mov r15, r14
.cl_scan:
    cmp r14, r13
    jae .cl_name_done
    movzx eax, byte [r12 + r14]
    cmp al, '>'
    je .cl_name_done
    cmp al, ' '
    jbe .cl_name_done
    cmp al, '/'
    je .cl_name_done
    inc r14
    jmp .cl_scan
.cl_name_done:
    mov rbx, r14
    sub rbx, r15                ; close tag name len
    ; Advance past '>' (SSE2 fast-path)
    mov rdi, r12
    mov rsi, r14
    mov rdx, r13
    mov cl, '>'
    call html_scan_byte
    mov r14, rax
    cmp r14, r13
    jae .cl_match
    inc r14
.cl_match:
    test rbx, rbx
    jz .main_loop
    lea rdi, [r12 + r15]
    mov rsi, rbx
    call dom_tag_from_name
    mov r8d, eax                ; closing tag_id
    ; Document parse: </body> and </html> do not close anything (later content stays in body)
    cmp qword [rbp - HP_DOCMODE], 0
    je .cl_search
    cmp r8d, TAG_BODY
    je .main_loop
    cmp r8d, TAG_HTML
    je .main_loop
.cl_search:

    ; Search stack from sp-1 down to 1 (never pop root at 0)
    mov r9, [rbp - HP_SP]
    dec r9
    mov r10, [rbp - HP_DOC]
    mov r10, [r10 + DOC_NODES_PTR]
.pop_search:
    cmp r9, 1
    jl .main_loop
    mov eax, [rbp - HP_STACK_OFF + r9 * 4]
    shl rax, 7
    mov ecx, [r10 + rax + NODE_TAG_ID]
    cmp ecx, r8d
    jne .pop_next
    cmp r8d, TAG_UNKNOWN
    jne .pop_found
    ; For TAG_UNKNOWN, compare stored tag name CI
    push r8
    push r9
    push r10
    mov rdi, [r10 + rax + NODE_TEXT_PTR]
    mov esi, [r10 + rax + NODE_TEXT_LEN]
    lea rdx, [r12 + r15]
    mov rcx, rbx
    call str_eq_ci
    pop r10
    pop r9
    pop r8
    test eax, eax
    jnz .pop_found
.pop_next:
    dec r9
    jmp .pop_search
.pop_found:
    mov [rbp - HP_SP], r9
    jmp .main_loop

.handle_open:
    inc r14                     ; skip '<'
    mov r15, r14                ; tag_name_start
.op_name:
    cmp r14, r13
    jae .op_name_done
    movzx eax, byte [r12 + r14]
    cmp al, '>'
    je .op_name_done
    cmp al, '/'
    je .op_name_done
    cmp al, ' '
    jbe .op_name_done
    inc r14
    jmp .op_name
.op_name_done:
    lea rax, [r12 + r15]
    mov [rbp - HP_TNAME_PTR], rax
    mov rbx, r14
    sub rbx, r15
    mov [rbp - HP_TNAME_LEN], rbx

.create_elem:
    mov rdi, [rbp - HP_TNAME_PTR]
    mov rsi, [rbp - HP_TNAME_LEN]
    call dom_tag_from_name
    mov rbx, rax                ; tag_id

    ; Implied html/head/body (document parse only): structural tags are
    ; checked first, then head-only elements go to head, other elements start body.
    cmp qword [rbp - HP_DOCMODE], 0
    je .after_implied
    cmp ebx, TAG_HTML
    jne .im_nothtml
    cmp qword [rbp - HP_HTMLN], -1
    jne .skip_to_gt             ; second <html>: ignore
    jmp .after_implied
.im_nothtml:
    cmp ebx, TAG_BODY
    jne .im_ensure_html
    mov rdi, [rbp - HP_DOC]
    mov eax, [rdi + DOC_BODY_NODE]
    cmp eax, -1
    je .im_ensure_html
    ; Late <body>: its attributes go onto the existing body (TAG_BR = void, never pushed).
    ; shortcut: existing attributes are not kept over the new ones, fix if a page needs it
    mov [rbp - HP_NEW_NODE], rax
    mov ebx, TAG_BR
    jmp .parse_attrs
.im_ensure_html:
    cmp qword [rbp - HP_HTMLN], -1
    jne .im_have_html
    mov edx, TAG_HTML
    call .hp_make
.im_have_html:
    call .hp_top_tag
    mov r8d, eax
    cmp r8d, TAG_HTML
    je .im_struct
    cmp r8d, TAG_HEAD
    jne .after_implied          ; inside body or another element: normal
.im_struct:
    mov rdi, [rbp - HP_DOC]
    cmp dword [rdi + DOC_BODY_NODE], -1
    jne .after_implied
    cmp ebx, TAG_HEAD
    jne .im_nothead
    cmp qword [rbp - HP_HEADN], -1
    jne .skip_to_gt             ; second <head>: ignore
    jmp .after_implied
.im_nothead:
    cmp ebx, TAG_BODY
    jne .im_other
    cmp r8d, TAG_HEAD
    jne .after_implied
    dec qword [rbp - HP_SP]     ; <body> closes an open head
    jmp .after_implied
.im_other:
    call .hp_is_head_el
    test eax, eax
    jz .im_bodyel
    cmp r8d, TAG_HEAD
    je .after_implied
    cmp qword [rbp - HP_HEADN], -1
    jne .im_reopen
    mov edx, TAG_HEAD
    call .hp_make
    jmp .after_implied
.im_reopen:
    ; head was closed (</head>) but head-only content follows: put it back in head
    mov rax, [rbp - HP_SP]
    mov rcx, [rbp - HP_HEADN]
    mov [rbp - HP_STACK_OFF + rax * 4], ecx
    inc rax
    mov [rbp - HP_SP], rax
    jmp .after_implied
.im_bodyel:
    call .hp_open_body_from
    jmp .after_implied

.after_implied:
    ; HTML4/HTML5 standard implicit tag auto-closing rules:
    ; 1) Block start tags close an open <p> at top of stack
    ; 2) <li> closes an open <li>
    ; 3) <td>/<th> closes an open <td>/<th>; <tr> closes open <td>/<th>/<tr>
    mov r8, [rbp - HP_SP]
    cmp r8, 2
    jb .after_auto_close
    mov r9, [rbp - HP_DOC]
    mov r9, [r9 + DOC_NODES_PTR]
    mov eax, [rbp - HP_STACK_OFF + (r8 - 1) * 4]
    shl rax, 7
    mov ecx, [r9 + rax + NODE_TAG_ID]   ; top_tag_id

    cmp ecx, TAG_P
    jne .ac_chk_li
    ; Does opening tag rbx close <p>?
    cmp ebx, TAG_P
    je .ac_pop1
    cmp ebx, TAG_TABLE
    je .ac_pop1
    cmp ebx, TAG_DIV
    je .ac_pop1
    cmp ebx, TAG_BLOCKQUOTE
    je .ac_pop1
    cmp ebx, TAG_UL
    je .ac_pop1
    cmp ebx, TAG_OL
    je .ac_pop1
    cmp ebx, TAG_HR
    je .ac_pop1
    cmp ebx, TAG_PRE
    je .ac_pop1
    cmp ebx, TAG_FORM
    je .ac_pop1
    cmp ebx, TAG_SECTION
    je .ac_pop1
    cmp ebx, TAG_ARTICLE
    je .ac_pop1
    cmp ebx, TAG_MAIN
    je .ac_pop1
    cmp ebx, TAG_HEADER
    je .ac_pop1
    cmp ebx, TAG_NAV
    je .ac_pop1
    cmp ebx, TAG_FOOTER
    je .ac_pop1
    cmp ebx, TAG_ASIDE
    je .ac_pop1
    cmp ebx, TAG_CENTER
    je .ac_pop1
    cmp ebx, TAG_H1
    jb .ac_p_unk
    cmp ebx, TAG_H6
    jbe .ac_pop1
.ac_p_unk:
    cmp ebx, TAG_UNKNOWN
    jne .after_auto_close
    ; Also close <p> on <dl>, <dt>, <dd>, <address>
    mov rdi, [rbp - HP_TNAME_PTR]
    mov rsi, [rbp - HP_TNAME_LEN]
    lea rdx, [rel s_tag_dl]
    mov ecx, 2
    call str_eq_ci
    test eax, eax
    jnz .ac_pop1
    mov rdi, [rbp - HP_TNAME_PTR]
    mov rsi, [rbp - HP_TNAME_LEN]
    lea rdx, [rel s_tag_dt]
    mov ecx, 2
    call str_eq_ci
    test eax, eax
    jnz .ac_pop1
    mov rdi, [rbp - HP_TNAME_PTR]
    mov rsi, [rbp - HP_TNAME_LEN]
    lea rdx, [rel s_tag_dd]
    mov ecx, 2
    call str_eq_ci
    test eax, eax
    jnz .ac_pop1
    mov rdi, [rbp - HP_TNAME_PTR]
    mov rsi, [rbp - HP_TNAME_LEN]
    lea rdx, [rel s_tag_address]
    mov ecx, 7
    call str_eq_ci
    test eax, eax
    jnz .ac_pop1
    jmp .after_auto_close

.ac_chk_li:
    cmp ebx, TAG_LI
    jne .ac_chk_cell
    cmp ecx, TAG_LI
    je .ac_pop1
    jmp .after_auto_close

.ac_chk_cell:
    cmp ebx, TAG_TD
    je .ac_is_cell
    cmp ebx, TAG_TH
    je .ac_is_cell
    cmp ebx, TAG_TR
    je .ac_is_tr
    jmp .after_auto_close
.ac_is_cell:
    cmp ecx, TAG_TD
    je .ac_pop1
    cmp ecx, TAG_TH
    je .ac_pop1
    jmp .after_auto_close
.ac_is_tr:
    cmp ecx, TAG_TD
    je .ac_pop_tr
    cmp ecx, TAG_TH
    je .ac_pop_tr
    cmp ecx, TAG_TR
    je .ac_pop1
    jmp .after_auto_close
.ac_pop_tr:
    dec qword [rbp - HP_SP]
    mov r8, [rbp - HP_SP]
    cmp r8, 2
    jb .after_auto_close
    mov eax, [rbp - HP_STACK_OFF + (r8 - 1) * 4]
    shl rax, 7
    mov ecx, [r9 + rax + NODE_TAG_ID]
    cmp ecx, TAG_TR
    je .ac_pop1
    jmp .after_auto_close
.ac_pop1:
    dec qword [rbp - HP_SP]

.after_auto_close:
    ; Allocate NODE_ELEMENT under cur parent
    mov rax, [rbp - HP_SP]
    dec rax
    mov ecx, [rbp - HP_STACK_OFF + rax * 4]
    mov rdi, [rbp - HP_DOC]
    mov esi, NODE_ELEMENT
    mov edx, ebx
    call dom_alloc_node
    mov [rbp - HP_NEW_NODE], rax
    test rax, rax
    js .skip_to_gt

    ; If TAG_UNKNOWN, store lowercase tag name in NODE_TEXT_PTR/LEN
    cmp ebx, TAG_UNKNOWN
    jne .chk_body
    mov rdi, [rbp - HP_DOC]
    lea rdi, [rdi + DOC_ARENA]
    mov rsi, [rbp - HP_TNAME_PTR]
    mov rdx, [rbp - HP_TNAME_LEN]
    call arena_strdup
    test rax, rax
    jz .unk_stored
    mov rcx, [rbp - HP_TNAME_LEN]
    xor r8d, r8d
.unk_lc:
    cmp r8, rcx
    jae .unk_stored
    movzx edx, byte [rax + r8]
    cmp dl, 'A'
    jb .unk_lc_n
    cmp dl, 'Z'
    ja .unk_lc_n
    or dl, 32
    mov [rax + r8], dl
.unk_lc_n:
    inc r8
    jmp .unk_lc
.unk_stored:
    mov rdi, [rbp - HP_DOC]
    mov rdx, [rdi + DOC_NODES_PTR]
    mov rcx, [rbp - HP_NEW_NODE]
    shl rcx, 7
    mov [rdx + rcx + NODE_TEXT_PTR], rax
    mov eax, [rbp - HP_TNAME_LEN]
    mov [rdx + rcx + NODE_TEXT_LEN], eax
    jmp .parse_attrs

.chk_body:
    cmp ebx, TAG_SVG
    jne .chk_body2
    mov rdi, [rbp - HP_DOC]
    mov rdx, [rdi + DOC_NODES_PTR]
    mov rcx, [rbp - HP_NEW_NODE]
    shl rcx, 7
    or dword [rdx + rcx + NODE_FLAGS], NFLAG_IS_SVG
    jmp .parse_attrs
.chk_body2:
    cmp ebx, TAG_HTML
    jne .cb_head
    mov rax, [rbp - HP_NEW_NODE]
    mov [rbp - HP_HTMLN], rax
    jmp .parse_attrs
.cb_head:
    cmp ebx, TAG_HEAD
    jne .cb_body
    mov rax, [rbp - HP_NEW_NODE]
    cmp qword [rbp - HP_HEADN], -1
    jne .parse_attrs
    mov [rbp - HP_HEADN], rax
    jmp .parse_attrs
.cb_body:
    cmp ebx, TAG_BODY
    jne .parse_attrs
    mov rdi, [rbp - HP_DOC]
    cmp dword [rdi + DOC_BODY_NODE], -1
    jne .parse_attrs
    mov eax, [rbp - HP_NEW_NODE]
    mov [rdi + DOC_BODY_NODE], eax

.parse_attrs:
    mov qword [rbp - HP_SELF_CLOSE], 0
.attr_loop:
    cmp r14, r13
    jae .attrs_done
    movzx eax, byte [r12 + r14]
    cmp al, ' '
    jbe .attr_ws
    cmp al, '>'
    je .attr_gt
    cmp al, '/'
    je .attr_slash

    ; Read attribute name
    mov r15, r14
.an_scan:
    cmp r14, r13
    jae .an_done
    movzx eax, byte [r12 + r14]
    cmp al, ' '
    jbe .an_done
    cmp al, '='
    je .an_done
    cmp al, '>'
    je .an_done
    cmp al, '/'
    je .an_done
    inc r14
    jmp .an_scan
.an_done:
    lea rax, [r12 + r15]
    mov [rbp - HP_ANAME_PTR], rax
    mov rax, r14
    sub rax, r15
    mov [rbp - HP_ANAME_LEN], rax
    test rax, rax
    jz .attr_ws                 ; avoid stall

    ; Skip whitespace before possible '='
.av_ws1:
    cmp r14, r13
    jae .attr_bool
    cmp byte [r12 + r14], ' '
    ja .av_chk_eq
    inc r14
    jmp .av_ws1
.av_chk_eq:
    cmp byte [r12 + r14], '='
    jne .attr_bool
    inc r14                     ; skip '='
.av_ws2:
    cmp r14, r13
    jae .attr_bool
    cmp byte [r12 + r14], ' '
    ja .av_read
    inc r14
    jmp .av_ws2

.av_read:
    movzx eax, byte [r12 + r14]
    cmp al, '"'
    je .av_quoted
    cmp al, "'"
    je .av_quoted
    ; Unquoted value
    mov r15, r14
.av_unq:
    cmp r14, r13
    jae .av_unq_done
    movzx eax, byte [r12 + r14]
    cmp al, ' '
    jbe .av_unq_done
    cmp al, '>'
    je .av_unq_done
    cmp al, '/'
    jne .av_unq_inc
    lea rcx, [r14 + 1]
    cmp rcx, r13
    jae .av_unq_inc
    cmp byte [r12 + rcx], '>'
    je .av_unq_done
.av_unq_inc:
    inc r14
    jmp .av_unq
.av_unq_done:
    lea rsi, [r12 + r15]
    mov rdx, r14
    sub rdx, r15
    jmp .av_decode

.av_quoted:
    mov cl, al                  ; quote char
    inc r14
    mov r15, r14
    mov rdi, r12
    mov rsi, r14
    mov rdx, r13
    call html_scan_byte
    mov r14, rax
    mov rdx, r14
    sub rdx, r15
    cmp r14, r13
    jae .av_qdone
    inc r14                     ; skip closing quote
.av_qdone:
    lea rsi, [r12 + r15]

.av_decode:
    ; Decode entities in attribute value into arena
    mov rdi, [rbp - HP_DOC]
    lea rcx, [rbp - HP_DEC_LEN]
    call html_decode_arena
    mov r8, rax
    mov r9, [rbp - HP_DEC_LEN]
    jmp .attr_store

.attr_bool:
    lea r8, [rel tname_none]
    xor r9d, r9d

.attr_store:
    mov rdi, [rbp - HP_DOC]
    mov rsi, [rbp - HP_NEW_NODE]
    mov rdx, [rbp - HP_ANAME_PTR]
    mov rcx, [rbp - HP_ANAME_LEN]
    call dom_set_attr

    ; If onclick attr, set NFLAG_HAS_CLICK
    cmp qword [rbp - HP_ANAME_LEN], 7
    jne .attr_loop
    mov rdi, [rbp - HP_ANAME_PTR]
    lea rsi, [rel s_attr_onclick]
    mov edx, 7
    call str_casecmp
    test rax, rax
    jnz .attr_loop
    mov rdi, [rbp - HP_DOC]
    mov rdx, [rdi + DOC_NODES_PTR]
    mov rcx, [rbp - HP_NEW_NODE]
    shl rcx, 7
    or dword [rdx + rcx + NODE_FLAGS], NFLAG_HAS_CLICK
    jmp .attr_loop

.attr_ws:
    inc r14
    jmp .attr_loop
.attr_slash:
    lea rax, [r14 + 1]
    cmp rax, r13
    jae .attr_ws
    cmp byte [r12 + rax], '>'
    jne .attr_ws
    mov qword [rbp - HP_SELF_CLOSE], 1
    add r14, 2
    jmp .attrs_done
.attr_gt:
    inc r14

.attrs_done:
    ; Handle <input>: allocate 256-byte editable buffer and copy initial value
    cmp ebx, TAG_INPUT
    jne .chk_raw
    mov rdi, [rbp - HP_DOC]
    lea rdi, [rdi + DOC_ARENA]
    mov esi, 256
    call arena_alloc
    test rax, rax
    jz .chk_raw
    push rax
    mov rdi, rax
    mov esi, 256
    call mem_zero
    pop rax
    mov r15, rax                ; input_buf
    mov rdi, [rbp - HP_DOC]
    mov rdx, [rdi + DOC_NODES_PTR]
    mov rcx, [rbp - HP_NEW_NODE]
    shl rcx, 7
    mov [rdx + rcx + NODE_INPUT_BUF], r15

    ; Copy initial 'value' attribute if present
    mov rsi, [rbp - HP_NEW_NODE]
    lea rdx, [rel s_attr_value]
    mov ecx, 5
    lea r8, [rbp - HP_TMP_VP]
    lea r9, [rbp - HP_TMP_VL]
    call dom_get_attr
    test eax, eax
    jz .chk_raw
    mov rcx, [rbp - HP_TMP_VL]
    cmp rcx, 255
    jbe .inp_len_ok
    mov rcx, 255
.inp_len_ok:
    push rcx
    mov rdi, r15
    mov rsi, [rbp - HP_TMP_VP]
    mov rdx, rcx
    call mem_copy
    pop rcx
    mov byte [r15 + rcx], 0
    mov rdi, [rbp - HP_DOC]
    mov rdx, [rdi + DOC_NODES_PTR]
    mov rax, [rbp - HP_NEW_NODE]
    shl rax, 7
    mov [rdx + rax + NODE_INPUT_LEN], ecx

.chk_raw:
    cmp qword [rbp - HP_SELF_CLOSE], 1
    je .main_loop

    ; Raw text elements: <script>, <style>, and <noscript> (scripting-enabled HTML5)
    cmp ebx, TAG_SCRIPT
    je .raw_script
    cmp ebx, TAG_STYLE
    je .raw_style
    cmp ebx, TAG_NOSCRIPT
    je .raw_noscript

    ; Void elements: never push onto stack
    mov rdi, [rbp - HP_TNAME_PTR]
    mov rsi, [rbp - HP_TNAME_LEN]
    mov edx, ebx
    call is_void_tag
    test eax, eax
    jnz .main_loop

    ; Push element onto open-tag stack
    mov rax, [rbp - HP_SP]
    cmp rax, 255
    jae .main_loop
    mov ecx, [rbp - HP_NEW_NODE]
    mov [rbp - HP_STACK_OFF + rax * 4], ecx
    inc rax
    mov [rbp - HP_SP], rax
    jmp .main_loop

.raw_script:
    lea rdx, [rel s_end_script]
    mov ecx, 8
    jmp .raw_scan
.raw_style:
    lea rdx, [rel s_end_style]
    mov ecx, 7
    jmp .raw_scan
.raw_noscript:
    lea rdx, [rel s_end_noscript]
    mov ecx, 10
.raw_scan:
    lea rdi, [r12 + r14]
    mov rsi, r13
    sub rsi, r14
    call str_find_substr_ci
    test rax, rax
    js .raw_to_eof
    mov r15, rax                ; raw text len
    jmp .raw_store
.raw_to_eof:
    mov r15, r13
    sub r15, r14
.raw_store:
    test r15, r15
    jz .raw_advance
    ; Copy raw text into arena without entity decoding
    mov rdi, [rbp - HP_DOC]
    lea rdi, [rdi + DOC_ARENA]
    lea rsi, [r12 + r14]
    mov rdx, r15
    call arena_strdup
    test rax, rax
    jz .raw_advance
    mov rbx, rax
    mov rdi, [rbp - HP_DOC]
    mov esi, NODE_TEXT
    xor edx, edx
    mov ecx, [rbp - HP_NEW_NODE]
    call dom_alloc_node
    test rax, rax
    js .raw_advance
    mov rdi, [rbp - HP_DOC]
    mov rdx, [rdi + DOC_NODES_PTR]
    shl rax, 7
    mov [rdx + rax + NODE_TEXT_PTR], rbx
    mov [rdx + rax + NODE_TEXT_LEN], r15d
.raw_advance:
    add r14, r15
    ; Skip past closing </script...> / </style...>
    jmp .skip_to_gt

; --- helpers for implied elements (frame-relative, called from the loop above) ---
; eax = tag id of the element on top of the open-element stack (0 for the document)
.hp_top_tag:
    mov rax, [rbp - HP_SP]
    dec rax
    mov ecx, [rbp - HP_STACK_OFF + rax * 4]
    mov rdx, [rbp - HP_DOC]
    mov rdx, [rdx + DOC_NODES_PTR]
    shl rcx, 7
    mov eax, [rdx + rcx + NODE_TAG_ID]
    ret
; Create element edx (html/head/body) under the stack top and push it.
.hp_make:
    mov rax, [rbp - HP_SP]
    dec rax
    mov ecx, [rbp - HP_STACK_OFF + rax * 4]
    mov rdi, [rbp - HP_DOC]
    mov esi, NODE_ELEMENT
    push rdx
    call dom_alloc_node
    pop rdx
    test rax, rax
    js .hpm_ret
    mov rcx, [rbp - HP_SP]
    cmp rcx, 255
    jae .hpm_ret
    mov [rbp - HP_STACK_OFF + rcx * 4], eax
    inc rcx
    mov [rbp - HP_SP], rcx
    mov rdi, [rbp - HP_DOC]
    cmp edx, TAG_HTML
    jne .hpm_head
    mov [rbp - HP_HTMLN], rax
    ret
.hpm_head:
    cmp edx, TAG_HEAD
    jne .hpm_body
    mov [rbp - HP_HEADN], rax
    ret
.hpm_body:
    cmp dword [rdi + DOC_BODY_NODE], -1
    jne .hpm_ret
    mov [rdi + DOC_BODY_NODE], eax
.hpm_ret:
    ret
; Start the body from the current insertion point (root, html or head). Keeps rbx.
.hp_open_body:
    cmp qword [rbp - HP_HTMLN], -1
    jne .hob_h
    mov edx, TAG_HTML
    call .hp_make
.hob_h:
    call .hp_top_tag
    mov r8d, eax
.hp_open_body_from:
    cmp r8d, TAG_HEAD
    jne .hob_mk
    dec qword [rbp - HP_SP]
.hob_mk:
    mov edx, TAG_BODY
    jmp .hp_make
; eax = 1 if the tag being opened (rbx, name in frame) belongs in head. r8d = top tag.
.hp_is_head_el:
    mov eax, 1
    cmp ebx, TAG_TITLE
    je .hhe_ret
    cmp ebx, TAG_STYLE
    je .hhe_ret
    cmp ebx, TAG_SCRIPT
    je .hhe_ret
    cmp ebx, TAG_LINK
    je .hhe_ret
    cmp ebx, TAG_TEMPLATE
    je .hhe_ret
    xor eax, eax
    cmp ebx, TAG_NOSCRIPT
    jne .hhe_unk
    cmp r8d, TAG_HEAD           ; <noscript> belongs in head only when head is open
    sete al
    ret
.hhe_unk:
    cmp ebx, TAG_UNKNOWN
    jne .hhe_ret
    push r8
    mov rdi, [rbp - HP_TNAME_PTR]
    mov rsi, [rbp - HP_TNAME_LEN]
    lea rdx, [rel s_tag_meta]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .hhe_pop
    mov rdi, [rbp - HP_TNAME_PTR]
    mov rsi, [rbp - HP_TNAME_LEN]
    lea rdx, [rel s_tag_base]
    mov ecx, 4
    call str_eq_ci
.hhe_pop:
    pop r8
.hhe_ret:
    ret

.done:
    xor eax, eax
    add rsp, HP_FRAME
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; html_parse(rdi=doc_ptr, rsi=html_ptr, rdx=html_len) -> rax = 0 ok
; ============================================================================
html_parse:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    call dom_reset
    mov [rbx + DOC_RAW_HTML_PTR], r12
    mov [rbx + DOC_RAW_HTML_LEN], r13d

    ; Allocate root NODE_DOCUMENT (node 0)
    mov rdi, rbx
    mov esi, NODE_DOCUMENT
    xor edx, edx
    mov ecx, -1
    call dom_alloc_node
    test rax, rax
    js .err

    mov rdi, rbx
    xor esi, esi                ; root = 0
    mov rdx, r12
    mov rcx, r13
    call html_parse_into

    ; Fallback DOC_BODY_NODE to 0 if no <body> was encountered
    cmp dword [rbx + DOC_BODY_NODE], -1
    jne .ok
    mov dword [rbx + DOC_BODY_NODE], 0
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

; ============================================================================
; html_parse_fragment(rdi=doc_ptr, rsi=parent_node_idx, rdx=html_ptr, rcx=html_len) -> rax
; ============================================================================
html_parse_fragment:
    test esi, esi
    js .err
    cmp esi, [rdi + DOC_NODE_COUNT]
    jae .err
    jmp html_parse_into
.err:
    mov rax, -1
    ret

; Helper: dom_is_in_doc(rdi=doc_ptr, esi=node_idx) -> eax = 1 if attached to root 0, else 0
dom_is_in_doc:
    mov r8, [rdi + DOC_NODES_PTR]
    mov r9d, [rdi + DOC_NODE_COUNT]
    mov edx, esi
    mov ecx, 256
.l:
    test edx, edx
    jz .yes
    js .no
    cmp edx, r9d
    jae .no
    dec ecx
    jz .no
    movsxd rax, edx
    shl rax, 7
    mov edx, [r8 + rax + NODE_PARENT]
    jmp .l
.yes:
    mov eax, 1
    ret
.no:
    xor eax, eax
    ret

; ============================================================================
; dom_get_by_id(rdi=doc_ptr, rsi=id_ptr, rdx=id_len) -> rax = node_idx or -1
; ============================================================================
dom_get_by_id:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24                 ; [rsp]=vp, [rsp+8]=vl
    mov rbx, rdi                ; doc
    mov r12, rsi                ; id_ptr
    mov r13, rdx                ; id_len
    mov r14d, [rbx + DOC_NODE_COUNT]
    xor r15d, r15d              ; i = 0
.loop:
    cmp r15d, r14d
    jae .not_found
    mov rax, [rbx + DOC_NODES_PTR]
    mov rcx, r15
    shl rcx, 7
    cmp dword [rax + rcx + NODE_TYPE], NODE_ELEMENT
    jne .next
    mov rdi, rbx
    mov esi, r15d
    call dom_is_in_doc
    test eax, eax
    jz .next
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_attr_id]
    mov ecx, 2
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jz .next
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    mov rdx, r12
    mov rcx, r13
    call str_eq
    test eax, eax
    jnz .found
.next:
    inc r15d
    jmp .loop
.found:
    mov eax, r15d
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.not_found:
    mov rax, -1
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: class_list_contains(rdi=cls_str, rsi=cls_len, rdx=want, rcx=want_len) -> eax=1/0
; ============================================================================
class_list_contains:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    xor rbx, rbx                ; pos = 0
.loop:
    cmp rbx, r13
    jae .no
    ; Skip spaces
    cmp byte [r12 + rbx], ' '
    jbe .inc_ws
    mov r8, rbx                 ; tok_start
.tok:
    cmp rbx, r13
    jae .tok_end
    cmp byte [r12 + rbx], ' '
    jbe .tok_end
    inc rbx
    jmp .tok
.tok_end:
    mov rsi, rbx
    sub rsi, r8
    lea rdi, [r12 + r8]
    mov rdx, r14
    mov rcx, r15
    call str_eq
    test eax, eax
    jnz .yes
    jmp .loop
.inc_ws:
    inc rbx
    jmp .loop
.yes:
    mov eax, 1
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.no:
    xor eax, eax
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: dom_node_matches_simple(rdi=doc, rsi=node_idx, rdx=sel_ptr, rcx=sel_len) -> eax=1/0
; Supports *, tag, #id, .class, [attr], [attr=val], [attr~=val] (with quotes &
; backslash escapes), :link, :first-child, :root, and arbitrary chaining (.a.b[c=d]).
; Strictly rejects invalid syntax (e.g. unquoted spaces in [attr=a b], leading \., ;).
; ============================================================================
dom_node_matches_simple:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 168                ; [rsp]=vp, [rsp+8]=vl, [rsp+16]=node_idx, [rsp+24]=op(0/1/2),
                                ; [rsp+32]=aname_ptr, [rsp+40]=aname_len, [rsp+48..167]=val_buf[120]
    mov rbx, rdi                ; doc
    mov [rsp + 16], rsi         ; node_idx
    mov r12, rdx                ; sel_ptr
    mov r13, rcx                ; sel_len

    ; Trim whitespace
.tl:
    test r13, r13
    jz .no
    cmp byte [r12], ' '
    ja .tr
    inc r12
    dec r13
    jmp .tl
.tr:
    test r13, r13
    jz .no
    cmp byte [r12 + r13 - 1], ' '
    ja .chk_elem
    dec r13
    jmp .tr

.chk_elem:
    mov rax, [rbx + DOC_NODES_PTR]
    mov rcx, [rsp + 16]
    shl rcx, 7
    lea r14, [rax + rcx]        ; node_ptr
    cmp dword [r14 + NODE_TYPE], NODE_ELEMENT
    jne .no

    xor r15, r15                ; pos = 0
    ; Optional leading tag or universal '*' (if first char is not '.', '#', '[', ':')
    movzx eax, byte [r12]
    cmp al, '*'
    jne .not_star
    inc r15
    jmp .parts
.not_star:
    cmp al, '.'
    je .parts
    cmp al, '#'
    je .parts
    cmp al, '['
    je .parts
    cmp al, ':'
    je .parts
    cmp al, ';'
    je .no
    cmp al, '\'
    je .no                      ; escaped leading char (e.g. \.parser) is not a valid HTML tag
    ; Scan tag name until '.', '#', '[', ':', or end
.tag_scan:
    cmp r15, r13
    jae .tag_check
    movzx eax, byte [r12 + r15]
    cmp al, '.'
    je .tag_check
    cmp al, '#'
    je .tag_check
    cmp al, '['
    je .tag_check
    cmp al, ':'
    je .tag_check
    cmp al, ';'
    je .no
    cmp al, '\'
    je .no
    inc r15
    jmp .tag_scan
.tag_check:
    cmp r15, 1
    jne .tag_cmp
    cmp byte [r12], '*'
    je .parts
.tag_cmp:
    mov rdi, r12
    mov rsi, r15
    call dom_tag_from_name
    cmp eax, [r14 + NODE_TAG_ID]
    jne .no
    cmp eax, TAG_UNKNOWN
    jne .parts
    mov rdi, [r14 + NODE_TEXT_PTR]
    mov esi, [r14 + NODE_TEXT_LEN]
    mov rdx, r12
    mov rcx, r15
    call str_eq_ci
    test eax, eax
    jz .no

.parts:
    cmp r15, r13
    jae .yes
    movzx eax, byte [r12 + r15]
    inc r15
    cmp al, '#'
    je .part_id_cls
    cmp al, '.'
    je .part_id_cls
    cmp al, '['
    je .part_attr
    cmp al, ':'
    je .part_pseudo
    jmp .no

.part_id_cls:
    mov r8, r15                 ; part_start
.part_scan:
    cmp r15, r13
    jae .part_end
    movzx ecx, byte [r12 + r15]
    cmp cl, '.'
    je .part_end
    cmp cl, '#'
    je .part_end
    cmp cl, '['
    je .part_end
    cmp cl, ':'
    je .part_end
    cmp cl, ';'
    je .no
    cmp cl, '\'
    je .no
    inc r15
    jmp .part_scan
.part_end:
    mov r9, r15
    sub r9, r8                  ; part_len
    test r9, r9
    jz .no
    cmp al, '#'
    je .chk_id
    jmp .chk_cls

.chk_id:
    push r8
    push r9
    mov rdi, rbx
    mov rsi, [rsp + 16 + 16]
    lea rdx, [rel s_attr_id]
    mov ecx, 2
    lea r8, [rsp + 16]
    lea r9, [rsp + 16 + 8]
    call dom_get_attr
    pop r9
    pop r8
    test eax, eax
    jz .no
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    lea rdx, [r12 + r8]
    mov rcx, r9
    call str_eq
    test eax, eax
    jz .no
    jmp .parts

.chk_cls:
    push r8
    push r9
    mov rdi, rbx
    mov rsi, [rsp + 16 + 16]
    lea rdx, [rel s_attr_class]
    mov ecx, 5
    lea r8, [rsp + 16]
    lea r9, [rsp + 16 + 8]
    call dom_get_attr
    pop r9
    pop r8
    test eax, eax
    jz .no
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    lea rdx, [r12 + r8]
    mov rcx, r9
    call class_list_contains
    test eax, eax
    jz .no
    jmp .parts

    ; --- Attribute selector: [attr], [attr=val], [attr~=val] ---
.part_attr:
    ; Skip leading ws inside '['
.pa_ws1:
    cmp r15, r13
    jae .no
    cmp byte [r12 + r15], ' '
    ja .pa_name
    inc r15
    jmp .pa_ws1
.pa_name:
    mov r8, r15                 ; aname_start
.pa_nscan:
    cmp r15, r13
    jae .no
    movzx eax, byte [r12 + r15]
    cmp al, ']'
    je .pa_ndone
    cmp al, '='
    je .pa_ndone
    cmp al, '~'
    je .pa_ndone
    cmp al, ' '
    jbe .pa_ndone
    inc r15
    jmp .pa_nscan
.pa_ndone:
    mov r9, r15
    sub r9, r8
    test r9, r9
    jz .no
    lea rax, [r12 + r8]
    mov [rsp + 32], rax         ; aname_ptr
    mov [rsp + 40], r9          ; aname_len

    ; Skip ws after attr name
.pa_ws2:
    cmp r15, r13
    jae .no
    cmp byte [r12 + r15], ' '
    ja .pa_op
    inc r15
    jmp .pa_ws2
.pa_op:
    movzx eax, byte [r12 + r15]
    cmp al, ']'
    je .pa_exists
    cmp al, '='
    je .pa_eq
    cmp al, '~'
    jne .no
    inc r15
    cmp r15, r13
    jae .no
    cmp byte [r12 + r15], '='
    jne .no
    mov qword [rsp + 24], 2     ; op = ~=
    inc r15
    jmp .pa_val_ws
.pa_eq:
    mov qword [rsp + 24], 1     ; op = =
    inc r15
    jmp .pa_val_ws
.pa_exists:
    inc r15                     ; past ']'
    mov rdi, rbx
    mov rsi, [rsp + 16]
    mov rdx, [rsp + 32]
    mov rcx, [rsp + 40]
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jz .no
    jmp .parts

.pa_val_ws:
    cmp r15, r13
    jae .no
    cmp byte [r12 + r15], ' '
    ja .pa_val
    inc r15
    jmp .pa_val_ws
.pa_val:
    ; Decode expected value into [rsp + 48 .. rsp + 167] (r9 = out_len)
    xor r9, r9
    movzx eax, byte [r12 + r15]
    cmp al, '"'
    je .pa_quoted
    cmp al, "'"
    je .pa_quoted

    ; Unquoted IDENT value (allows \x escape, rejects unescaped whitespace + extra token!)
.pa_unq:
    cmp r15, r13
    jae .no
    movzx eax, byte [r12 + r15]
    cmp al, ']'
    je .pa_val_end
    cmp al, ' '
    jbe .pa_unq_tail_ws
    cmp al, '"'
    je .no
    cmp al, "'"
    je .no
    cmp al, '\'
    jne .pa_unq_emit
    inc r15
    cmp r15, r13
    jae .no
    movzx eax, byte [r12 + r15]
.pa_unq_emit:
    cmp r9, 118
    jae .pa_unq_inc
    mov [rsp + 48 + r9], al
    inc r9
.pa_unq_inc:
    inc r15
    jmp .pa_unq

.pa_unq_tail_ws:
    ; After unquoted value, ONLY whitespace followed by ']' is valid!
    cmp r15, r13
    jae .no
    movzx eax, byte [r12 + r15]
    cmp al, ']'
    je .pa_val_end
    cmp al, ' '
    ja .no                      ; e.g. [class=second two] -> INVALID!
    inc r15
    jmp .pa_unq_tail_ws

.pa_quoted:
    mov dl, al                  ; quote char
    inc r15
.pa_qloop:
    cmp r15, r13
    jae .no
    movzx eax, byte [r12 + r15]
    cmp al, dl
    je .pa_qclose
    cmp al, '\'
    jne .pa_qemit
    inc r15
    cmp r15, r13
    jae .no
    movzx eax, byte [r12 + r15]
.pa_qemit:
    cmp r9, 118
    jae .pa_qinc
    mov [rsp + 48 + r9], al
    inc r9
.pa_qinc:
    inc r15
    jmp .pa_qloop
.pa_qclose:
    inc r15                     ; past closing quote
.pa_qtail:
    cmp r15, r13
    jae .no
    movzx eax, byte [r12 + r15]
    cmp al, ']'
    je .pa_val_end
    cmp al, ' '
    ja .no                      ; e.g. [class="one" "two"] -> INVALID!
    inc r15
    jmp .pa_qtail

.pa_val_end:
    inc r15                     ; past ']'
    push r9
    mov rdi, rbx
    mov rsi, [rsp + 16 + 8]
    mov rdx, [rsp + 32 + 8]
    mov rcx, [rsp + 40 + 8]
    lea r8, [rsp + 8]
    lea r9, [rsp + 8 + 8]
    call dom_get_attr
    pop r9
    test eax, eax
    jz .no
    cmp qword [rsp + 24], 2
    je .pa_cmp_tilde
    ; op == '=': exact match
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    lea rdx, [rsp + 48]
    mov rcx, r9
    call str_eq
    test eax, eax
    jz .no
    jmp .parts
.pa_cmp_tilde:
    ; op == '~=': whitespace-separated word match (empty value never matches)
    test r9, r9
    jz .no
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    lea rdx, [rsp + 48]
    mov rcx, r9
    call class_list_contains
    test eax, eax
    jz .no
    jmp .parts

    ; --- Pseudo-class selector (:link, :root, :first-child, :not(...), :is(...), :where(...)) ---
.part_pseudo:
    mov r8, r15
.pp_scan:
    cmp r15, r13
    jae .pp_end
    movzx eax, byte [r12 + r15]
    cmp al, '('
    je .pp_func
    cmp al, '.'
    je .pp_end
    cmp al, '#'
    je .pp_end
    cmp al, '['
    je .pp_end
    cmp al, ':'
    je .pp_end
    inc r15
    jmp .pp_scan
.pp_func:
    ; Functional pseudo-class name in [r12+r8 .. r12+r15], args inside (...)
    mov r9, r15
    sub r9, r8                  ; func name len
    inc r15                     ; skip '('
    mov r10, r15                ; arg_start
    mov ecx, 1                  ; paren depth
.ppf_scan:
    cmp r15, r13
    jae .no
    movzx eax, byte [r12 + r15]
    cmp al, '('
    jne .ppf_rp
    inc ecx
    jmp .ppf_next
.ppf_rp:
    cmp al, ')'
    jne .ppf_next
    dec ecx
    jz .ppf_close
.ppf_next:
    inc r15
    jmp .ppf_scan
.ppf_close:
    mov r11, r15
    sub r11, r10                ; arg_len
    inc r15                     ; consume ')'
    ; Check :not(...)
    cmp r9, 3
    jne .ppf_chk_is
    movzx eax, byte [r12 + r8]
    or al, 0x20
    cmp al, 'n'
    jne .ppf_chk_is
    movzx eax, byte [r12 + r8 + 1]
    or al, 0x20
    cmp al, 'o'
    jne .ppf_chk_is
    movzx eax, byte [r12 + r8 + 2]
    or al, 0x20
    cmp al, 't'
    jne .ppf_chk_is
    ; Evaluate :not(inner): match fails if inner matches!
    mov rdi, rbx
    mov rsi, [rsp + 16]
    lea rdx, [r12 + r10]
    mov rcx, r11
    call dom_node_matches_simple
    test eax, eax
    jnz .no
    jmp .parts
.ppf_chk_is:
    ; Check :is(...) or :where(...)
    cmp r9, 2
    je .ppf_is_go
    cmp r9, 5
    jne .no
.ppf_is_go:
    mov rdi, rbx
    mov rsi, [rsp + 16]
    lea rdx, [r12 + r10]
    mov rcx, r11
    call dom_node_matches_simple
    test eax, eax
    jz .no
    jmp .parts
.pp_end:
    mov r9, r15
    sub r9, r8
    ; :link -> TAG_A with href
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel s_pseudo_link]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .pp_link
    ; :root -> TAG_HTML
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel s_pseudo_root]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .pp_root
    ; :first-child -> first NODE_ELEMENT child of parent
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel s_pseudo_fchild]
    mov ecx, 11
    call str_eq_ci
    test eax, eax
    jnz .pp_fchild
    jmp .no                     ; :hover, :visited, :focus, etc. -> no match at rest

.pp_link:
    cmp dword [r14 + NODE_TAG_ID], TAG_A
    jne .no
    mov rdi, rbx
    mov rsi, [rsp + 16]
    lea rdx, [rel s_attr_href]
    mov ecx, 4
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jz .no
    jmp .parts

.pp_root:
    cmp dword [r14 + NODE_TAG_ID], TAG_HTML
    jne .no
    jmp .parts

.pp_fchild:
    mov eax, [r14 + NODE_PARENT]
    test eax, eax
    js .no
    mov r8, [rbx + DOC_NODES_PTR]
    shl rax, 7
    mov ecx, [r8 + rax + NODE_FIRST_CHILD]
.fc_loop:
    test ecx, ecx
    js .no
    movsxd rdx, ecx
    shl rdx, 7
    cmp dword [r8 + rdx + NODE_TYPE], NODE_ELEMENT
    je .fc_chk
    mov ecx, [r8 + rdx + NODE_NEXT_SIBLING]
    jmp .fc_loop
.fc_chk:
    cmp ecx, [rsp + 16]
    jne .no
    jmp .parts

.yes:
    mov eax, 1
    add rsp, 168
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.no:
    xor eax, eax
    add rsp, 168
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; dom_query_selector(rdi=doc, rsi=sel_ptr, rdx=sel_len) -> rax = node_idx or -1
; ============================================================================
dom_query_selector:
    sub rsp, 16
    mov rcx, rsp                ; out_arr (1 dword)
    mov r8d, 1                  ; max_count = 1
    call dom_query_selector_all
    test rax, rax
    jz .none
    mov eax, [rsp]
    add rsp, 16
    ret
.none:
    mov rax, -1
    add rsp, 16
    ret

; ============================================================================
; dom_query_selector_all(rdi=doc, rsi=sel_ptr, rdx=sel_len, rcx=out_arr, r8=max_cnt) -> rax=cnt
; ============================================================================
dom_query_selector_all:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24                 ; [rsp]=out_arr, [rsp+8]=max_cnt, [rsp+16]=found_cnt
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov [rsp], rcx
    mov [rsp + 8], r8
    mov qword [rsp + 16], 0

    test r8, r8
    jz .done
    mov r14d, [rbx + DOC_NODE_COUNT]
    xor r15d, r15d
.loop:
    cmp r15d, r14d
    jae .done
    mov rdi, rbx
    mov esi, r15d
    call dom_is_in_doc
    test eax, eax
    jz .next
    mov rdi, rbx
    mov esi, r15d
    mov rdx, r12
    mov rcx, r13
    call dom_node_matches_simple
    test eax, eax
    jz .next
    mov rax, [rsp + 16]
    mov rcx, [rsp]
    mov [rcx + rax * 4], r15d
    inc rax
    mov [rsp + 16], rax
    cmp rax, [rsp + 8]
    jae .done
.next:
    inc r15d
    jmp .loop
.done:
    mov rax, [rsp + 16]
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal recursive helper: text_walk(rdi=doc, rsi=node_idx, rdx=buf, rcx=cap, r8=pos_ptr)
; ============================================================================
text_walk:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                ; doc
    mov r12, rdx                ; buf
    mov r13, rcx                ; cap (usable, excl NUL)
    mov r14, r8                 ; pos_ptr

    test esi, esi
    js .done
    cmp esi, [rbx + DOC_NODE_COUNT]
    jae .done

    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rsi, esi
    shl rsi, 7
    lea r15, [rax + rsi]        ; node_ptr

    cmp dword [r15 + NODE_TYPE], NODE_TEXT
    jne .children
    ; Append text content
    mov rax, [r14]              ; cur_pos
    mov rcx, r13
    sub rcx, rax                ; rem
    jbe .done
    mov edx, [r15 + NODE_TEXT_LEN]
    cmp rdx, rcx
    cmova rdx, rcx
    test rdx, rdx
    jz .done
    lea rdi, [r12 + rax]
    mov rsi, [r15 + NODE_TEXT_PTR]
    push rdx
    call mem_copy
    pop rdx
    add [r14], rdx
    jmp .done

.children:
    mov esi, [r15 + NODE_FIRST_CHILD]
.cloop:
    test esi, esi
    js .done
    push rsi
    mov rdi, rbx
    mov rdx, r12
    mov rcx, r13
    mov r8, r14
    call text_walk
    pop rsi
    mov rax, [rbx + DOC_NODES_PTR]
    shl rsi, 7
    mov esi, [rax + rsi + NODE_NEXT_SIBLING]
    jmp .cloop
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; dom_get_text_content(rdi=doc, rsi=node_idx, rdx=out_buf, rcx=out_cap) -> rax = len
; ============================================================================
dom_get_text_content:
    test rcx, rcx
    jz .zero
    push rdx
    sub rsp, 16
    mov qword [rsp], 0
    dec rcx                     ; reserve NUL
    mov r8, rsp
    call text_walk
    mov rax, [rsp]
    add rsp, 16
    pop rdx
    mov byte [rdx + rax], 0
    ret
.zero:
    xor eax, eax
    ret

; ============================================================================
; dom_set_text_content(rdi=doc, rsi=node_idx, rdx=text_ptr, rcx=text_len) -> rax = 0/-1
; ============================================================================
dom_set_text_content:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx
    mov r14, rcx

    test r12d, r12d
    js .err
    cmp r12d, [rbx + DOC_NODE_COUNT]
    jae .err

    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r12d
    shl rcx, 7
    cmp dword [rax + rcx + NODE_TYPE], NODE_TEXT
    je .set_leaf_text
    mov dword [rax + rcx + NODE_FIRST_CHILD], -1
    mov dword [rax + rcx + NODE_LAST_CHILD], -1

    test r14, r14
    jz .dirty

    lea rdi, [rbx + DOC_ARENA]
    mov rsi, r13
    mov rdx, r14
    call arena_strdup
    test rax, rax
    jz .err
    mov r13, rax

    mov rdi, rbx
    mov esi, NODE_TEXT
    xor edx, edx
    mov ecx, r12d
    call dom_alloc_node
    test rax, rax
    js .err
    mov rcx, [rbx + DOC_NODES_PTR]
    shl rax, 7
    mov [rcx + rax + NODE_TEXT_PTR], r13
    mov [rcx + rax + NODE_TEXT_LEN], r14d
    jmp .dirty

.set_leaf_text:
    test r14, r14
    jz .set_leaf_empty
    lea rdi, [rbx + DOC_ARENA]
    mov rsi, r13
    mov rdx, r14
    call arena_strdup
    test rax, rax
    jz .err
    mov r13, rax
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r12d
    shl rcx, 7
    mov [rax + rcx + NODE_TEXT_PTR], r13
    mov [rax + rcx + NODE_TEXT_LEN], r14d
    jmp .dirty
.set_leaf_empty:
    mov qword [rax + rcx + NODE_TEXT_PTR], 0
    mov dword [rax + rcx + NODE_TEXT_LEN], 0

.dirty:
    mov dword [rbx + DOC_DIRTY], 1
    xor eax, eax
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.err:
    mov rax, -1
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; dom_set_inner_html(rdi=doc, rsi=node_idx, rdx=html_ptr, rcx=html_len) -> rax = 0/-1
; ============================================================================
dom_set_inner_html:
    push rbx
    mov rbx, rdi
    test esi, esi
    js .err
    cmp esi, [rbx + DOC_NODE_COUNT]
    jae .err

    mov rax, [rbx + DOC_NODES_PTR]
    movsxd r8, esi
    shl r8, 7
    mov dword [rax + r8 + NODE_FIRST_CHILD], -1
    mov dword [rax + r8 + NODE_LAST_CHILD], -1

    call html_parse_fragment
    mov dword [rbx + DOC_DIRTY], 1
    pop rbx
    ret
.err:
    mov rax, -1
    pop rbx
    ret

; ============================================================================
; Internal: buf_append(rdi=buf, rsi=cap, rdx=pos_ptr, rcx=src, r8=src_len)
; ============================================================================
buf_append:
    mov rax, [rdx]
    mov r9, rsi
    sub r9, rax
    jbe .done
    cmp r8, r9
    cmova r8, r9
    test r8, r8
    jz .done
    push rdx
    push r8
    add rdi, rax
    mov rsi, rcx
    mov rdx, r8
    call mem_copy
    pop r8
    pop rdx
    add [rdx], r8
.done:
    ret

buf_append_ch:
    ; rdi=buf, rsi=cap, rdx=pos_ptr, cl=ch
    mov rax, [rdx]
    cmp rax, rsi
    jae .done
    mov [rdi + rax], cl
    inc qword [rdx]
.done:
    ret

; ============================================================================
; Internal: outer_walk(rdi=doc, rsi=node_idx, rdx=buf, rcx=cap, r8=pos_ptr)
; ============================================================================
outer_walk:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24                 ; [rsp]=tname_ptr, [rsp+8]=tname_len
    mov rbx, rdi
    mov r12, rdx
    mov r13, rcx
    mov r14, r8

    test esi, esi
    js .done
    cmp esi, [rbx + DOC_NODE_COUNT]
    jae .done

    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rsi, esi
    shl rsi, 7
    lea r15, [rax + rsi]

    mov eax, [r15 + NODE_TYPE]
    cmp eax, NODE_TEXT
    je .ser_text
    cmp eax, NODE_DOCUMENT
    je .ser_children_only
    cmp eax, 5                  ; NODE_FRAGMENT
    je .ser_children_only

    ; Element: resolve tag name
    mov edi, [r15 + NODE_TAG_ID]
    cmp edi, TAG_UNKNOWN
    jne .known_tag
    mov rax, [r15 + NODE_TEXT_PTR]
    mov ecx, [r15 + NODE_TEXT_LEN]
    test rax, rax
    jnz .got_tag
.known_tag:
    call dom_tag_name
    push rax
    mov rdi, rax
    call str_len
    mov rcx, rax
    pop rax
.got_tag:
    mov [rsp], rax
    mov [rsp + 8], rcx

    ; Emit '<' + tag_name
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov cl, '<'
    call buf_append_ch
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov rcx, [rsp]
    mov r8, [rsp + 8]
    call buf_append

    ; Emit attributes
    mov eax, [r15 + NODE_FIRST_ATTR]
.aloop:
    test eax, eax
    js .ad_done
    mov rcx, [rbx + DOC_ATTRS_PTR]
    movsxd rdx, eax
    shl rdx, 5
    add rcx, rdx
    push rcx
    ; ' ' + name + '="' + val + '"'
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov cl, ' '
    call buf_append_ch
    mov r9, [rsp]
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov rcx, [r9 + ATTR_NAME_PTR]
    mov r8d, [r9 + ATTR_NAME_LEN]
    call buf_append
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov cl, '='
    call buf_append_ch
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov cl, '"'
    call buf_append_ch
    mov r9, [rsp]
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov rcx, [r9 + ATTR_VAL_PTR]
    mov r8d, [r9 + ATTR_VAL_LEN]
    call buf_append
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov cl, '"'
    call buf_append_ch
    pop rcx
    mov eax, [rcx + ATTR_NEXT]
    jmp .aloop

.ad_done:
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov cl, '>'
    call buf_append_ch

    ; Void tags have no children or closing tag
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    mov edx, [r15 + NODE_TAG_ID]
    call is_void_tag
    test eax, eax
    jnz .done

    ; Serialize children
    mov esi, [r15 + NODE_FIRST_CHILD]
.ecloop:
    test esi, esi
    js .close_tag
    push rsi
    mov rdi, rbx
    mov rdx, r12
    mov rcx, r13
    mov r8, r14
    call outer_walk
    pop rsi
    mov rax, [rbx + DOC_NODES_PTR]
    shl rsi, 7
    mov esi, [rax + rsi + NODE_NEXT_SIBLING]
    jmp .ecloop

.close_tag:
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov cl, '<'
    call buf_append_ch
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov cl, '/'
    call buf_append_ch
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov rcx, [rsp]
    mov r8, [rsp + 8]
    call buf_append
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov cl, '>'
    call buf_append_ch
    jmp .done

.ser_text:
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov rcx, [r15 + NODE_TEXT_PTR]
    mov r8d, [r15 + NODE_TEXT_LEN]
    call buf_append
    jmp .done

.ser_children_only:
    mov esi, [r15 + NODE_FIRST_CHILD]
.dcloop:
    test esi, esi
    js .done
    push rsi
    mov rdi, rbx
    mov rdx, r12
    mov rcx, r13
    mov r8, r14
    call outer_walk
    pop rsi
    mov rax, [rbx + DOC_NODES_PTR]
    shl rsi, 7
    mov esi, [rax + rsi + NODE_NEXT_SIBLING]
    jmp .dcloop

.done:
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; dom_get_outer_html(rdi=doc, rsi=node_idx, rdx=out_buf, rcx=out_cap) -> rax = len
; ============================================================================
dom_get_outer_html:
    test rcx, rcx
    jz .zero
    push rdx
    sub rsp, 16
    mov qword [rsp], 0
    dec rcx
    mov r8, rsp
    call outer_walk
    mov rax, [rsp]
    add rsp, 16
    pop rdx
    mov byte [rdx + rax], 0
    ret
.zero:
    xor eax, eax
    ret

; ============================================================================
; dom_create_node(rdi=doc, esi=type, edx=tag_id) -> rax = node_idx or -1
; Allocates a detached DOM node (parent = -1).
; ============================================================================
dom_create_node:
    mov ecx, -1
    jmp dom_alloc_node

; ============================================================================
; dom_create_element(rdi=doc, esi=tag_id) -> rax = node_idx or -1
; Allocates a detached NODE_ELEMENT with the given tag_id.
; ============================================================================
dom_create_element:
    mov edx, esi
    mov esi, NODE_ELEMENT
    mov ecx, -1
    jmp dom_alloc_node

; ============================================================================
; dom_remove_child(rdi=doc, esi=parent_idx, edx=child_idx) -> rax = child_idx or -1
; Unlinks child_idx from parent_idx's child list and marks DOC_DIRTY = 1.
; ============================================================================
dom_remove_child:
    test esi, esi
    js .err
    test edx, edx
    js .err
    mov eax, [rdi + DOC_NODE_COUNT]
    cmp esi, eax
    jae .err
    cmp edx, eax
    jae .err

    mov r8, [rdi + DOC_NODES_PTR]
    movsxd r9, esi
    shl r9, 7
    lea r9, [r8 + r9]           ; parent DomNode*

    mov r10d, -1                ; prev = -1
    mov ecx, [r9 + NODE_FIRST_CHILD]
.walk:
    test ecx, ecx
    js .err
    cmp ecx, edx
    je .found
    mov r10d, ecx
    movsxd rax, ecx
    shl rax, 7
    mov ecx, [r8 + rax + NODE_NEXT_SIBLING]
    jmp .walk

.found:
    movsxd r11, edx
    shl r11, 7
    lea r11, [r8 + r11]         ; child DomNode*
    mov eax, [r11 + NODE_NEXT_SIBLING]

    test r10d, r10d
    js .was_first
    movsxd rcx, r10d
    shl rcx, 7
    mov [r8 + rcx + NODE_NEXT_SIBLING], eax
    jmp .chk_last
.was_first:
    mov [r9 + NODE_FIRST_CHILD], eax
.chk_last:
    cmp [r9 + NODE_LAST_CHILD], edx
    jne .detach
    mov [r9 + NODE_LAST_CHILD], r10d
.detach:
    mov dword [r11 + NODE_PARENT], -1
    mov dword [r11 + NODE_NEXT_SIBLING], -1
    mov dword [rdi + DOC_DIRTY], 1
    mov eax, edx
    ret
.err:
    mov rax, -1
    ret

; ============================================================================
; dom_append_child(rdi=doc, esi=parent_idx, edx=child_idx) -> rax = child_idx or -1
; Appends child_idx to parent_idx (detaching from any previous parent first).
; Marks DOC_DIRTY = 1.
; ============================================================================
dom_append_child:
    test esi, esi
    js .err
    test edx, edx
    js .err
    cmp esi, edx
    je .err
    mov eax, [rdi + DOC_NODE_COUNT]
    cmp esi, eax
    jae .err
    cmp edx, eax
    jae .err

    push rbx
    push r12
    push r13
    mov rbx, rdi                ; doc
    mov r12d, esi               ; parent_idx
    mov r13d, edx               ; child_idx

    ; If child already has a parent, detach from old parent first
    mov r8, [rbx + DOC_NODES_PTR]
    movsxd rcx, r13d
    shl rcx, 7
    mov esi, [r8 + rcx + NODE_PARENT]
    test esi, esi
    js .link
    mov rdi, rbx
    mov edx, r13d
    call dom_remove_child

.link:
    mov r8, [rbx + DOC_NODES_PTR]
    movsxd r9, r12d
    shl r9, 7
    lea r9, [r8 + r9]           ; parent DomNode*
    movsxd r10, r13d
    shl r10, 7
    lea r10, [r8 + r10]         ; child DomNode*

    mov [r10 + NODE_PARENT], r12d
    mov dword [r10 + NODE_NEXT_SIBLING], -1

    mov eax, [r9 + NODE_LAST_CHILD]
    test eax, eax
    js .first
    movsxd rcx, eax
    shl rcx, 7
    mov [r8 + rcx + NODE_NEXT_SIBLING], r13d
    mov [r9 + NODE_LAST_CHILD], r13d
    jmp .done
.first:
    mov [r9 + NODE_FIRST_CHILD], r13d
    mov [r9 + NODE_LAST_CHILD], r13d
.done:
    mov dword [rbx + DOC_DIRTY], 1
    mov eax, r13d
    pop r13
    pop r12
    pop rbx
    ret
.err:
    mov rax, -1
    ret

; ============================================================================
; Internal: _b64_val(al=ch) -> eax = 0..63, -2 for '=', -1 for skip/invalid
; ============================================================================
_b64_val:
    cmp al, 'A'
    jb .chk_dig
    cmp al, 'Z'
    jbe .upper
    cmp al, 'a'
    jb .chk_us
    cmp al, 'z'
    jbe .lower
    mov eax, -1
    ret
.upper:
    movzx eax, al
    sub eax, 'A'
    ret
.lower:
    movzx eax, al
    sub eax, 'a' - 26
    ret
.chk_us:
    cmp al, '_'
    jne .inv
    mov eax, 63
    ret
.chk_dig:
    cmp al, '0'
    jb .chk_sym
    cmp al, '9'
    jbe .dig
    cmp al, '='
    je .pad
    mov eax, -1
    ret
.dig:
    movzx eax, al
    sub eax, '0' - 52
    ret
.chk_sym:
    cmp al, '+'
    je .v62
    cmp al, '-'
    je .v62
    cmp al, '/'
    je .v63
.inv:
    mov eax, -1
    ret
.v62:
    mov eax, 62
    ret
.v63:
    mov eax, 63
    ret
.pad:
    mov eax, -2
    ret

; ============================================================================
; base64_decode(rdi=src, rsi=src_len, rdx=dst, rcx=dst_cap) -> rax = decoded_len
; Supports standard and URL-safe Base64, skips whitespace, safe for in-place (src==dst).
; ============================================================================
base64_decode:
    push rbx
    push r12
    push r13
    mov r8, rdi                 ; src
    mov r9, rsi                 ; src_len
    mov r10, rdx                ; dst
    mov r11, rcx                ; dst_cap
    xor r12, r12                ; in_pos
    xor r13, r13                ; out_pos
    xor ebx, ebx                ; bit_buf
    xor ecx, ecx                ; bit_cnt

.loop:
    cmp r12, r9
    jae .done
    mov al, [r8 + r12]
    inc r12
    call _b64_val
    cmp eax, -2
    je .done                    ; '=' padding terminates stream
    test eax, eax
    js .loop                    ; skip whitespace/unknown
    shl ebx, 6
    or ebx, eax
    add ecx, 6
    cmp ecx, 8
    jb .loop
    sub ecx, 8
    mov eax, ebx
    shr eax, cl
    cmp r13, r11
    jae .loop
    mov [r10 + r13], al
    inc r13
    jmp .loop

.done:
    mov rax, r13
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _hex_nib(al=ch) -> eax = 0..15 or -1
; ============================================================================
_hex_nib:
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
; data_uri_decode(rdi=uri_ptr, rsi=uri_len, rdx=dst, rcx=dst_cap) -> rax = decoded_len (-1 err)
; Decodes RFC 2397 data:[<mediatype>][;base64],<data> (including %XX URL-encoded
; base64 or text payloads, such as W3C Acid2's data:image/png;base64,...%2F...
; and data:text/css,.picture%20%7B...%7D!).
; ============================================================================
data_uri_decode:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi                ; uri_ptr
    mov r13, rsi                ; uri_len
    mov r14, rdx                ; dst
    mov r15, rcx                ; dst_cap

    cmp r13, 6
    jb .err
    mov rdi, r12
    lea rsi, [rel s_data_pfx]
    mov edx, 5
    call str_casecmp
    test rax, rax
    jnz .err

    ; Scan header [5..comma) to locate ','
    mov rbx, 5
.find_comma:
    cmp rbx, r13
    jae .err
    cmp byte [r12 + rbx], ','
    je .got_comma
    inc rbx
    jmp .find_comma

.got_comma:
    ; Check if header [5..rbx) ends with ";base64" (CI)
    xor r8d, r8d                ; is_b64 = 0
    mov rax, rbx
    sub rax, 5
    cmp rax, 7
    jb .pct_decode
    push r8
    lea rdi, [r12 + rbx - 7]
    lea rsi, [rel s_b64_marker]
    mov edx, 7
    call str_casecmp
    pop r8
    test rax, rax
    jnz .pct_decode
    mov r8d, 1                  ; is_b64 = 1

.pct_decode:
    ; Percent-decode payload [rbx+1 .. r13) into dst (r14, cap r15)
    inc rbx
    xor r9, r9                  ; out_len = 0
.ploop:
    cmp rbx, r13
    jae .pct_done
    movzx eax, byte [r12 + rbx]
    cmp al, '%'
    jne .pemit
    lea rdx, [rbx + 2]
    cmp rdx, r13
    jae .pemit
    mov al, [r12 + rbx + 1]
    call _hex_nib
    test eax, eax
    js .p_lit_pct
    mov ecx, eax
    shl ecx, 4
    mov al, [r12 + rbx + 2]
    call _hex_nib
    test eax, eax
    js .p_lit_pct
    or eax, ecx
    add rbx, 3
    jmp .pstore
.p_lit_pct:
    mov eax, '%'
.pemit:
    inc rbx
.pstore:
    cmp r9, r15
    jae .ploop
    mov [r14 + r9], al
    inc r9
    jmp .ploop

.pct_done:
    test r8d, r8d
    jz .ret_pct
    ; Base64-decode in-place (dst -> dst, guaranteed decoded_len <= r9)
    mov rdi, r14
    mov rsi, r9
    mov rdx, r14
    mov rcx, r15
    call base64_decode
    jmp .ret_ok

.ret_pct:
    mov rax, r9
.ret_ok:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.err:
    mov rax, -1
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Shadow DOM v1 API (Lazy-allocated int32[DOM_MAX_NODES] maps: 0 KB if unused!)
; ============================================================================

; dom_attach_shadow(rdi=doc_ptr, esi=host_node_idx, edx=mode) -> eax=shadow_root_idx or -1
; mode: 0 = "open", 1 = "closed"
dom_attach_shadow:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx

    test rbx, rbx
    jz .fail
    test r12d, r12d
    js .fail
    cmp r12d, [rbx + DOC_NODE_COUNT]
    jae .fail

    ; Lazily allocate shadow maps on first attachShadow call
    cmp qword [rbx + DOC_SHADOW_MAP_PTR], 0
    jne .maps_ready
    mov rdi, DOM_MAX_NODES * 4
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rbx + DOC_SHADOW_MAP_PTR], rax
    mov rdi, rax
    mov eax, -1
    mov ecx, DOM_MAX_NODES
    cld
    rep stosd

    mov rdi, DOM_MAX_NODES * 4
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rbx + DOC_SHADOW_HOST_PTR], rax
    mov rdi, rax
    mov eax, -1
    mov ecx, DOM_MAX_NODES
    cld
    rep stosd

.maps_ready:
    mov r8, [rbx + DOC_SHADOW_MAP_PTR]
    movsxd rcx, r12d
    cmp dword [r8 + rcx * 4], -1
    jne .fail                   ; shadow root already attached to this host

    ; Allocate detached NODE_DOCUMENT container node for the shadow root
    mov rdi, rbx
    mov esi, NODE_DOCUMENT
    xor edx, edx
    mov ecx, -1
    call dom_alloc_node
    test eax, eax
    js .fail

    ; Record host <-> shadow_root mapping
    mov r8, [rbx + DOC_SHADOW_MAP_PTR]
    mov r9, [rbx + DOC_SHADOW_HOST_PTR]
    movsxd rcx, r12d
    mov [r8 + rcx * 4], eax
    movsxd rdx, eax
    mov [r9 + rdx * 4], r12d

    ; Store mode bit (0x100 = closed) on shadow root node & NFLAG_HAS_SHADOW on host
    mov r8, [rbx + DOC_NODES_PTR]
    shl rdx, 7
    test r13d, r13d
    jz .sr_open
    or dword [r8 + rdx + NODE_FLAGS], 0x100
.sr_open:
    shl rcx, 7
    or dword [r8 + rcx + NODE_FLAGS], NFLAG_HAS_SHADOW
    mov dword [rbx + DOC_DIRTY], 1
    pop r13
    pop r12
    pop rbx
    ret
.fail:
    mov eax, -1
    pop r13
    pop r12
    pop rbx
    ret

; dom_get_shadow_root(rdi=doc_ptr, esi=host_node_idx) -> eax=shadow_root_idx or -1
dom_get_shadow_root:
    test rdi, rdi
    jz .none
    test esi, esi
    js .none
    cmp esi, [rdi + DOC_NODE_COUNT]
    jae .none
    mov r8, [rdi + DOC_SHADOW_MAP_PTR]
    test r8, r8
    jz .none
    movsxd rax, esi
    mov eax, [r8 + rax * 4]
    ret
.none:
    mov eax, -1
    ret

; dom_get_shadow_host(rdi=doc_ptr, esi=shadow_root_idx) -> eax=host_node_idx or -1
dom_get_shadow_host:
    test rdi, rdi
    jz .none
    test esi, esi
    js .none
    cmp esi, [rdi + DOC_NODE_COUNT]
    jae .none
    mov r8, [rdi + DOC_SHADOW_HOST_PTR]
    test r8, r8
    jz .none
    movsxd rax, esi
    mov eax, [r8 + rax * 4]
    ret
.none:
    mov eax, -1
    ret

%ifidn __OUTPUT_FORMAT__, elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
