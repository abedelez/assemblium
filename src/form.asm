; src/form.asm - HTML form submission: builds the form data set from the DOM
; (WHATWG HTML "constructing the entry list") and sends it as a GET query or a
; POST body.
;
; Convention inside this file: r15 = ctx (struct on the frame of
; browser_submit_form), r12 = doc, rbx = browser state. Helpers keep them.

%include "syscall.inc"
%include "abi.inc"

extern mem_alloc_pages, mem_free_pages, mem_copy, str_eq_ci, url_encode, url_resolve
extern dom_get_attr, dom_get_text_content
extern browser_navigate, browser_navigate_ex

global browser_submit_form, form_radio_select
global form_set_file, form_note_typed, form_file_label, form_files_reset
extern dom_set_attr, str_len
extern sys_openat, sys_close, sys_fstat, sys_read_full, sys_getrandom
extern g_form_ctype, g_form_ctype_len

; ctx fields
%define C_BUF       0           ; qword: output buffer
%define C_LEN       8           ; qword: bytes used
%define C_CAP       16          ; qword: capacity
%define C_SCR1      24          ; qword: scratch (textarea/option text)
%define C_SCR2      32          ; qword: scratch (CRLF-normalised value)
%define C_NAME      40          ; qword: current control name ptr
%define C_NAMEL     48          ; qword
%define C_NODE      56          ; dword: walk cursor
%define C_TRIG      60          ; dword: trigger (submitter) node
%define C_FORM      64          ; dword
%define C_OPT       68          ; dword: option cursor
%define C_SELIDX    72          ; dword
%define C_FIRSTIDX  76          ; dword
%define C_MULT      80          ; dword
%define C_T0        88          ; qword: type attr ptr
%define C_T1        96          ; qword: type attr len
%define C_TMP       104         ; 16 bytes: attr out
%define C_MODE      120         ; dword: 0 urlencoded, 1 multipart/form-data
%define C_ABORT     124         ; dword: 1 = do not send (unreadable file, buffer full)
%define C_ALLOC     128         ; qword: bytes mapped for the body buffer
%define C_CTLEN     136         ; qword: length of the Content-Type value
%define C_BOUND     144         ; 40 bytes: boundary
%define C_CT        184         ; 100 bytes: "multipart/form-data; boundary=" + boundary
%define CTX_SIZE    320
%define FM_URLBUF   CTX_SIZE
%define FM_FRAME    (CTX_SIZE + URL_MAX_LEN + 32)

%define FM_VALCAP   65536       ; one text value is cut at 64 KiB
%define FM_URL_CAP  (1024 * 1024)
%define FM_FILE_MAX (8 * 1024 * 1024)   ; largest file that is uploaded
%define FM_MP_CAP   (FM_FILE_MAX + 1024 * 1024)
%define BOUND_LEN   35
%define FS_MAX      16
%define FS_SIZE     576
%define FS_PTR      0           ; qword: node pointer (0 = free slot)
%define FS_PLEN     8           ; qword
%define FS_LLEN     16          ; qword
%define FS_PATH     24          ; 256 bytes (NUL terminated)
%define FS_LABEL    280         ; 288 bytes: "Choose File - name"
%define FM_SCRATCH  (FM_VALCAP * 3)

section .rodata
s_type:         db "type"
s_name:         db "name"
s_value:        db "value"
s_disabled:     db "disabled"
s_multiple:     db "multiple"
s_selected:     db "selected"
s_action:       db "action"
s_method:       db "method"
s_post:         db "post"
s_option:       db "option"
s_submit:       db "submit"
s_image:        db "image"
s_button:       db "button"
s_reset:        db "reset"
s_checkbox:     db "checkbox"
s_radio:        db "radio"
s_checked:      db "checked"
s_on:           db "on"
s_file:         db "file"
s_method_post:  db "post"
s_enctype:      db "enctype"
s_formenctype:  db "formenctype"
s_multipart:    db "multipart/form-data"
s_ct_pre:       db "multipart/form-data; boundary="
s_ct_pre_len    equ $ - s_ct_pre
s_bound_pre:    db "----AsmFormBoundary"
s_dd:           db "--"
s_crlf:         db 13, 10
s_crlf2:        db 13, 10, 13, 10
s_cd:           db 'Content-Disposition: form-data; name="'
s_cd_len        equ $ - s_cd
s_fn:           db '"; filename="'
s_fn_len        equ $ - s_fn
s_ctype_hdr:    db '"', 13, 10, "Content-Type: "
s_ctype_hdr_len equ $ - s_ctype_hdr
s_q_crlf2:      db '"', 13, 10, 13, 10
s_octet:        db "application/octet-stream"
s_octet_len     equ $ - s_octet
s_nofile:       db "Choose File - No file chosen"
s_nofile_len    equ $ - s_nofile
s_label_pre:    db "Choose File - "
s_label_pre_len equ $ - s_label_pre
hex_lc:         db "0123456789abcdef"
e_q:            db "%22"
e_cr:           db "%0D"
e_lf:           db "%0A"
; extension -> media type (NUL separated, ends with an empty extension)
mime_tab:
    db "txt", 0, "text/plain", 0
    db "html", 0, "text/html", 0
    db "htm", 0, "text/html", 0
    db "css", 0, "text/css", 0
    db "js", 0, "text/javascript", 0
    db "json", 0, "application/json", 0
    db "xml", 0, "text/xml", 0
    db "csv", 0, "text/csv", 0
    db "png", 0, "image/png", 0
    db "jpg", 0, "image/jpeg", 0
    db "jpeg", 0, "image/jpeg", 0
    db "gif", 0, "image/gif", 0
    db "webp", 0, "image/webp", 0
    db "svg", 0, "image/svg+xml", 0
    db "pdf", 0, "application/pdf", 0
    db "zip", 0, "application/zip", 0
    db 0

s_empty:        db 0

section .bss
align 8
g_fsel:         resb FS_MAX * FS_SIZE

section .text

; ----------------------------------------------------------------------------
; fm_attr(rdi=doc, esi=node, rdx=name, ecx=name_len) -> eax=found, rdx=ptr, rcx=len
; ----------------------------------------------------------------------------
fm_attr:
    sub rsp, 24
    mov qword [rsp], 0
    mov qword [rsp + 8], 0
    mov r8, rsp
    lea r9, [rsp + 8]
    call dom_get_attr
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    add rsp, 24
    ret

; fm_attr_or_empty: like fm_attr, but a missing attribute gives ptr=s_empty, len=0.
fm_attr_or_empty:
    push rbx
    call fm_attr
    test eax, eax
    jnz .ret
    lea rdx, [rel s_empty]
    xor ecx, ecx
.ret:
    pop rbx
    ret

; ----------------------------------------------------------------------------
; fm_next(rdi=doc, esi=cur, edx=root) -> eax = next node in document order
; inside root's subtree, or -1.
; ----------------------------------------------------------------------------
fm_next:
    mov rax, [rdi + DOC_NODES_PTR]
    movsxd rcx, esi
    shl rcx, 7
    mov r8d, [rax + rcx + NODE_FIRST_CHILD]
    test r8d, r8d
    jns .ret
.up:
    cmp esi, edx
    je .end
    movsxd rcx, esi
    shl rcx, 7
    mov r8d, [rax + rcx + NODE_NEXT_SIBLING]
    test r8d, r8d
    jns .ret
    mov esi, [rax + rcx + NODE_PARENT]
    test esi, esi
    jns .up
.end:
    mov r8d, -1
.ret:
    mov eax, r8d
    ret

; ----------------------------------------------------------------------------
; fm_begin() -> eax=1 when the current node has a non-empty name and is not
; disabled; stores the name in ctx.
; ----------------------------------------------------------------------------
fm_begin:
    push rbx
    mov rdi, r12
    mov esi, [r15 + C_NODE]
    lea rdx, [rel s_disabled]
    mov ecx, 8
    call fm_attr
    test eax, eax
    jnz .no
    mov rdi, r12
    mov esi, [r15 + C_NODE]
    lea rdx, [rel s_name]
    mov ecx, 4
    call fm_attr
    test eax, eax
    jz .no
    test rcx, rcx
    jz .no
    mov [r15 + C_NAME], rdx
    mov [r15 + C_NAMEL], rcx
    mov eax, 1
    pop rbx
    ret
.no:
    xor eax, eax
    pop rbx
    ret

; fm_put_ch(al): append one byte, silently dropped when the buffer is full.
fm_put_ch:
    mov rcx, [r15 + C_LEN]
    cmp rcx, [r15 + C_CAP]
    jae .ret
    mov rdx, [r15 + C_BUF]
    mov [rdx + rcx], al
    inc qword [r15 + C_LEN]
.ret:
    ret

; ----------------------------------------------------------------------------
; fm_emit(rsi=value ptr, rdx=value len): add (current name, value) to the body.
; Newlines in the value are normalised to CRLF as the spec requires.
; ----------------------------------------------------------------------------
fm_emit:
    push rbx
    push r12
    push r13
    mov r12, rsi
    mov r13, rdx
    cmp r13, FM_VALCAP
    jbe .len_ok
    mov r13d, FM_VALCAP
.len_ok:
    mov rdi, [r15 + C_SCR2]
    xor ecx, ecx
    xor edx, edx
.n_loop:
    cmp rcx, r13
    jae .n_done
    movzx eax, byte [r12 + rcx]
    inc rcx
    cmp al, 13
    jne .n_lf
    mov byte [rdi + rdx], 13
    mov byte [rdi + rdx + 1], 10
    add rdx, 2
    cmp rcx, r13
    jae .n_done
    cmp byte [r12 + rcx], 10
    jne .n_loop
    inc rcx
    jmp .n_loop
.n_lf:
    cmp al, 10
    jne .n_plain
    mov byte [rdi + rdx], 13
    mov byte [rdi + rdx + 1], 10
    add rdx, 2
    jmp .n_loop
.n_plain:
    mov [rdi + rdx], al
    inc rdx
    jmp .n_loop
.n_done:
    mov r12, rdi                ; value ptr (scratch 2)
    mov r13, rdx                ; value len

    cmp dword [r15 + C_MODE], 0
    je .url
    call fm_mp_head
    lea rsi, [rel s_q_crlf2]
    mov edx, 5
    call fm_put_str
    mov rsi, r12
    mov rdx, r13
    call fm_put_str
    lea rsi, [rel s_crlf]
    mov edx, 2
    call fm_put_str
    jmp .done
.url:
    cmp qword [r15 + C_LEN], 0
    je .enc_name
    mov al, '&'
    call fm_put_ch
.enc_name:
    mov rcx, [r15 + C_CAP]
    sub rcx, [r15 + C_LEN]
    cmp rcx, 16
    jb .done
    mov rdi, [r15 + C_NAME]
    mov rsi, [r15 + C_NAMEL]
    mov rdx, [r15 + C_BUF]
    add rdx, [r15 + C_LEN]
    call url_encode
    add [r15 + C_LEN], rax
    mov al, '='
    call fm_put_ch
    mov rcx, [r15 + C_CAP]
    sub rcx, [r15 + C_LEN]
    cmp rcx, 16
    jb .done
    mov rdi, r12
    mov rsi, r13
    mov rdx, [r15 + C_BUF]
    add rdx, [r15 + C_LEN]
    call url_encode
    add [r15 + C_LEN], rax
.done:
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; fm_opt_val(esi=option node) -> rsi=ptr, rdx=len
; The value attribute, else the text with leading/trailing white space removed
; and inner runs collapsed to one space (built in scratch 1).
; ----------------------------------------------------------------------------
fm_opt_val:
    push rbx
    push r12
    push r13
    mov r13d, esi
    mov rdi, r12
    lea rdx, [rel s_value]
    mov ecx, 5
    call fm_attr
    test eax, eax
    jz .from_text
    mov rsi, rdx
    mov rdx, rcx
    jmp .ret
.from_text:
    mov rdi, r12
    mov esi, r13d
    mov rdx, [r15 + C_SCR1]
    mov ecx, FM_VALCAP
    call dom_get_text_content
    mov rsi, [r15 + C_SCR1]
    xor ecx, ecx                ; read idx
    xor edx, edx                ; write idx
    xor r8d, r8d                ; pending space
.c_loop:
    cmp rcx, rax
    jae .c_done
    movzx r9d, byte [rsi + rcx]
    inc rcx
    cmp r9b, ' '
    je .c_ws
    cmp r9b, 9
    jb .c_ch
    cmp r9b, 13
    ja .c_ch
.c_ws:
    mov r8d, 1
    jmp .c_loop
.c_ch:
    test r8d, r8d
    jz .c_put
    test edx, edx
    jz .c_nosp
    mov byte [rsi + rdx], ' '
    inc rdx
.c_nosp:
    xor r8d, r8d
.c_put:
    mov [rsi + rdx], r9b
    inc rdx
    jmp .c_loop
.c_done:
.ret:
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; fm_select(): emit the selected option(s) of the current <select>.
; Options are the <option> elements below it (also inside <optgroup>).
; shortcut: a single-select with size>1 and nothing selected still sends its
; first option (browsers send nothing); rare, fix if a page needs it.
; ----------------------------------------------------------------------------
fm_select:
    push rbx
    push r13
    push r14
    mov dword [r15 + C_SELIDX], -1
    mov dword [r15 + C_FIRSTIDX], -1
    mov rdi, r12
    mov esi, [r15 + C_NODE]
    lea rdx, [rel s_multiple]
    mov ecx, 8
    call fm_attr
    mov [r15 + C_MULT], eax
    mov eax, [r15 + C_NODE]
    mov [r15 + C_OPT], eax
.o_loop:
    mov rdi, r12
    mov esi, [r15 + C_OPT]
    mov edx, [r15 + C_NODE]
    call fm_next
    test eax, eax
    js .o_done
    mov [r15 + C_OPT], eax
    movsxd rcx, eax
    shl rcx, 7
    add rcx, [r12 + DOC_NODES_PTR]
    cmp dword [rcx + NODE_TYPE], NODE_ELEMENT
    jne .o_loop
    cmp dword [rcx + NODE_TAG_ID], TAG_UNKNOWN
    jne .o_loop
    mov rdi, [rcx + NODE_TEXT_PTR]
    mov esi, [rcx + NODE_TEXT_LEN]
    lea rdx, [rel s_option]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jz .o_loop
    mov rdi, r12
    mov esi, [r15 + C_OPT]
    lea rdx, [rel s_disabled]
    mov ecx, 8
    call fm_attr
    test eax, eax
    jnz .o_loop
    mov eax, [r15 + C_OPT]
    cmp dword [r15 + C_FIRSTIDX], 0
    jge .o_has_first
    mov [r15 + C_FIRSTIDX], eax
.o_has_first:
    mov rdi, r12
    mov esi, eax
    lea rdx, [rel s_selected]
    mov ecx, 8
    call fm_attr
    test eax, eax
    jz .o_loop
    cmp dword [r15 + C_MULT], 0
    jne .o_emit
    mov eax, [r15 + C_OPT]
    mov [r15 + C_SELIDX], eax   ; the last selected option wins
    jmp .o_loop
.o_emit:
    mov esi, [r15 + C_OPT]
    call fm_opt_val
    call fm_emit
    jmp .o_loop
.o_done:
    cmp dword [r15 + C_MULT], 0
    jne .ret
    mov esi, [r15 + C_SELIDX]
    test esi, esi
    jns .o_one
    mov esi, [r15 + C_FIRSTIDX]
    test esi, esi
    js .ret
.o_one:
    call fm_opt_val
    call fm_emit
.ret:
    pop r14
    pop r13
    pop rbx
    ret

; ----------------------------------------------------------------------------
; browser_submit_form(rdi=state_ptr, rsi=trigger_node_idx) -> rax
; The trigger is the clicked button (the submitter) or the control that
; received Enter. Not covered: form="id" association, fieldset disabled,
; <input type=image> coordinates, enctype=text/plain (sent as urlencoded).
; ----------------------------------------------------------------------------
browser_submit_form:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, FM_FRAME
    mov r15, rsp
    mov rbx, rdi
    lea r12, [rbx + BS_DOC]
    mov [r15 + C_TRIG], esi
    mov r13d, esi

.find_form:
    test r13d, r13d
    js .no_form
    movsxd rax, r13d
    shl rax, 7
    add rax, [r12 + DOC_NODES_PTR]
    cmp dword [rax + NODE_TAG_ID], TAG_FORM
    je .found_form
    mov r13d, [rax + NODE_PARENT]
    jmp .find_form

.found_form:
    mov [r15 + C_FORM], r13d
    mov qword [r15 + C_LEN], 0
    mov dword [r15 + C_MODE], 0
    mov dword [r15 + C_ABORT], 0
    ; multipart only for POST with enctype=multipart/form-data; a submit
    ; button's formenctype wins over the form's enctype. (GET ignores enctype;
    ; enctype=text/plain is not implemented and is sent as urlencoded.)
    mov rdi, r12
    mov esi, r13d
    lea rdx, [rel s_method]
    mov ecx, 6
    call fm_attr
    test eax, eax
    jz .alloc
    mov rdi, rdx
    mov rsi, rcx
    lea rdx, [rel s_method_post]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jz .alloc
    mov rdi, r12
    mov esi, [r15 + C_TRIG]
    lea rdx, [rel s_formenctype]
    mov ecx, 11
    call fm_attr
    test eax, eax
    jnz .enc_have
    mov rdi, r12
    mov esi, r13d
    lea rdx, [rel s_enctype]
    mov ecx, 7
    call fm_attr
    test eax, eax
    jz .alloc
.enc_have:
    mov rdi, rdx
    mov rsi, rcx
    lea rdx, [rel s_multipart]
    mov ecx, 19
    call str_eq_ci
    test eax, eax
    jz .alloc
    mov dword [r15 + C_MODE], 1
.alloc:
    mov edi, FM_URL_CAP
    mov eax, FM_MP_CAP
    cmp dword [r15 + C_MODE], 0
    cmovne edi, eax
    mov [r15 + C_CAP], rdi
    add rdi, FM_SCRATCH
    mov [r15 + C_ALLOC], rdi
    call mem_alloc_pages
    test rax, rax
    jz .no_form
    mov [r15 + C_BUF], rax
    add rax, [r15 + C_CAP]
    mov [r15 + C_SCR1], rax
    add rax, FM_VALCAP
    mov [r15 + C_SCR2], rax
    mov [r15 + C_NODE], r13d
    cmp dword [r15 + C_MODE], 0
    je .walk
    ; random boundary: fixed prefix + 16 hex digits
    lea rdi, [r15 + C_TMP]
    mov esi, 8
    xor edx, edx
    call sys_getrandom
    lea rdi, [r15 + C_BOUND]
    lea rsi, [rel s_bound_pre]
    mov edx, 19
    call mem_copy
    xor ecx, ecx
    lea r8, [rel hex_lc]
.hex:
    cmp ecx, 8
    jae .hex_done
    movzx eax, byte [r15 + C_TMP + rcx]
    mov edx, eax
    shr edx, 4
    mov dl, [r8 + rdx]
    mov [r15 + C_BOUND + 19 + rcx * 2], dl
    and eax, 15
    mov al, [r8 + rax]
    mov [r15 + C_BOUND + 20 + rcx * 2], al
    inc ecx
    jmp .hex
.hex_done:
    lea rdi, [r15 + C_CT]
    lea rsi, [rel s_ct_pre]
    mov edx, s_ct_pre_len
    call mem_copy
    lea rdi, [r15 + C_CT + s_ct_pre_len]
    lea rsi, [r15 + C_BOUND]
    mov edx, BOUND_LEN
    call mem_copy
    mov qword [r15 + C_CTLEN], s_ct_pre_len + BOUND_LEN

.walk:
    mov rdi, r12
    mov esi, [r15 + C_NODE]
    mov edx, r13d
    call fm_next
    test eax, eax
    js .walk_done
    mov [r15 + C_NODE], eax
    movsxd r14, eax
    shl r14, 7
    add r14, [r12 + DOC_NODES_PTR]
    cmp dword [r14 + NODE_TYPE], NODE_ELEMENT
    jne .walk
    mov eax, [r14 + NODE_TAG_ID]
    cmp eax, TAG_INPUT
    je .c_input
    cmp eax, TAG_BUTTON
    je .c_button
    cmp eax, TAG_TEXTAREA
    je .c_textarea
    cmp eax, TAG_SELECT
    je .c_select
    jmp .walk

.c_select:
    call fm_begin
    test eax, eax
    jz .walk
    call fm_select
    jmp .walk

.c_textarea:
    call fm_begin
    test eax, eax
    jz .walk
    mov rsi, [r14 + NODE_INPUT_BUF]
    test rsi, rsi
    jz .ta_text
    mov edx, [r14 + NODE_INPUT_LEN]
    call fm_emit
    jmp .walk
.ta_text:
    mov rdi, r12
    mov esi, [r15 + C_NODE]
    mov rdx, [r15 + C_SCR1]
    mov ecx, FM_VALCAP
    call dom_get_text_content
    mov rsi, [r15 + C_SCR1]
    mov rdx, rax
    ; the HTML parser drops one newline right after <textarea>
    test rdx, rdx
    jz .ta_emit
    cmp byte [rsi], 13
    je .ta_cr
    cmp byte [rsi], 10
    jne .ta_emit
    inc rsi
    dec rdx
    jmp .ta_emit
.ta_cr:
    inc rsi
    dec rdx
    jz .ta_emit
    cmp byte [rsi], 10
    jne .ta_emit
    inc rsi
    dec rdx
.ta_emit:
    call fm_emit
    jmp .walk

.c_button:
    mov eax, [r15 + C_NODE]
    cmp eax, [r15 + C_TRIG]
    jne .walk
    call fm_begin
    test eax, eax
    jz .walk
    mov rdi, r12
    mov esi, [r15 + C_NODE]
    lea rdx, [rel s_type]
    mov ecx, 4
    call fm_attr
    test eax, eax
    jz .btn_emit
    call fm_is_btn_nosubmit
    test eax, eax
    jnz .walk
.btn_emit:
    call fm_emit_value_attr
    jmp .walk

.c_input:
    call fm_begin
    test eax, eax
    jz .walk
    mov rdi, r12
    mov esi, [r15 + C_NODE]
    lea rdx, [rel s_type]
    mov ecx, 4
    call fm_attr
    test eax, eax
    jz .i_text
    mov [r15 + C_T0], rdx
    mov [r15 + C_T1], rcx
    lea rdx, [rel s_submit]
    mov ecx, 6
    call fm_type_is
    test eax, eax
    jnz .i_submit
    lea rdx, [rel s_image]
    mov ecx, 5
    call fm_type_is
    test eax, eax
    jnz .i_submit
    lea rdx, [rel s_button]
    mov ecx, 6
    call fm_type_is
    test eax, eax
    jnz .walk
    lea rdx, [rel s_reset]
    mov ecx, 5
    call fm_type_is
    test eax, eax
    jnz .walk
    lea rdx, [rel s_checkbox]
    mov ecx, 8
    call fm_type_is
    test eax, eax
    jnz .i_check
    lea rdx, [rel s_radio]
    mov ecx, 5
    call fm_type_is
    test eax, eax
    jnz .i_check
    lea rdx, [rel s_file]
    mov ecx, 4
    call fm_type_is
    test eax, eax
    jnz .i_file
.i_text:
    mov rsi, [r14 + NODE_INPUT_BUF]
    test rsi, rsi
    jz .i_attr
    mov edx, [r14 + NODE_INPUT_LEN]
    call fm_emit
    jmp .walk
.i_attr:
    call fm_emit_value_attr
    jmp .walk
.i_file:
    ; the path comes only from the file table (MCP type / CDP), never from a
    ; value attribute, so a page cannot pick a file by itself
    mov rdi, r14
    call fm_file_lookup
    cmp dword [r15 + C_MODE], 0
    jne .i_file_mp
    lea rsi, [rel s_empty]
    xor edx, edx
    test rax, rax
    jz .i_file_emit
    lea rsi, [rax + FS_PATH]
    mov rdx, [rax + FS_PLEN]
    call fm_basename
.i_file_emit:
    call fm_emit                ; urlencoded / GET: only the file name is sent
    jmp .walk
.i_file_mp:
    call fm_emit_file
    jmp .walk
.i_check:
    ; only checked boxes are sent; without a value attribute the value is "on"
    mov rdi, r12
    mov esi, [r15 + C_NODE]
    lea rdx, [rel s_checked]
    mov ecx, 7
    call fm_attr
    test eax, eax
    jz .walk
    mov rdi, r12
    mov esi, [r15 + C_NODE]
    lea rdx, [rel s_value]
    mov ecx, 5
    call fm_attr
    test eax, eax
    jnz .i_chk_emit
    lea rdx, [rel s_on]
    mov ecx, 2
.i_chk_emit:
    mov rsi, rdx
    mov rdx, rcx
    call fm_emit
    jmp .walk
.i_submit:
    mov eax, [r15 + C_NODE]
    cmp eax, [r15 + C_TRIG]
    jne .walk
    call fm_emit_value_attr
    jmp .walk

.walk_done:
    cmp dword [r15 + C_MODE], 0
    je .wd_end
    lea rsi, [rel s_dd]
    mov edx, 2
    call fm_put_str
    lea rsi, [r15 + C_BOUND]
    mov edx, BOUND_LEN
    call fm_put_str
    lea rsi, [rel s_dd]
    mov edx, 2
    call fm_put_str
    lea rsi, [rel s_crlf]
    mov edx, 2
    call fm_put_str
.wd_end:
    cmp dword [r15 + C_ABORT], 0
    jne .fail                   ; unreadable or too large file: send nothing
    ; --- action URL ---
    mov rdi, r12
    mov esi, r13d
    lea rdx, [rel s_action]
    mov ecx, 6
    call fm_attr_or_empty
    mov rsi, rdx
    mov rdx, rcx
    lea rdi, [rbx + BS_CUR_URL]
    lea rcx, [r15 + FM_URLBUF]
    mov r8d, URL_MAX_LEN
    call url_resolve
    test rax, rax
    jle .fail
    mov r14, rax                ; url len

    ; --- method ---
    mov rdi, r12
    mov esi, r13d
    lea rdx, [rel s_method]
    mov ecx, 6
    call fm_attr
    test eax, eax
    jz .do_get
    mov rdi, rdx
    mov rsi, rcx
    lea rdx, [rel s_post]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jz .do_get

    cmp dword [r15 + C_MODE], 0
    je .post_go
    lea rax, [r15 + C_CT]
    mov [rel g_form_ctype], rax
    mov rax, [r15 + C_CTLEN]
    mov [rel g_form_ctype_len], rax
.post_go:
    sub rsp, 16
    mov qword [rsp], 1
    mov rdi, rbx
    lea rsi, [r15 + FM_URLBUF]
    mov rdx, r14
    mov ecx, HTTP_POST
    mov r8, [r15 + C_BUF]
    mov r9, [r15 + C_LEN]
    call browser_navigate_ex
    add rsp, 16
    mov qword [rel g_form_ctype_len], 0
    mov r14, rax
    jmp .free

.do_get:
    mov rcx, [r15 + C_LEN]
    test rcx, rcx
    jz .nav_get
    cmp r14, URL_MAX_LEN - 2
    ja .nav_get                 ; no room for a query
    lea rdx, [r15 + FM_URLBUF]
    mov byte [rdx + r14], '?'
    inc r14
    mov rax, URL_MAX_LEN - 1
    sub rax, r14
    cmp rcx, rax
    cmova rcx, rax
    lea rdi, [rdx + r14]
    mov rsi, [r15 + C_BUF]
    mov rdx, rcx
    add r14, rcx
    call mem_copy
    mov byte [r15 + FM_URLBUF + r14], 0
.nav_get:
    mov rdi, rbx
    lea rsi, [r15 + FM_URLBUF]
    mov rdx, r14
    call browser_navigate
    mov r14, rax
    jmp .free

.fail:
    mov r14, -1
.free:
    mov rdi, [r15 + C_BUF]
    mov rsi, [r15 + C_ALLOC]
    call mem_free_pages
    mov rax, r14
    jmp .done

.no_form:
    xor eax, eax
.done:
    add rsp, FM_FRAME
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; fm_type_is(rdx=name, ecx=len) -> eax: does the saved type attr equal name?
fm_type_is:
    push rbx
    mov rdi, [r15 + C_T0]
    mov rsi, [r15 + C_T1]
    call str_eq_ci
    pop rbx
    ret

; fm_is_btn_nosubmit(rdx=type ptr, rcx=type len) -> eax=1 for type=button|reset
fm_is_btn_nosubmit:
    push rbx
    mov [r15 + C_T0], rdx
    mov [r15 + C_T1], rcx
    lea rdx, [rel s_button]
    mov ecx, 6
    call fm_type_is
    test eax, eax
    jnz .ret
    lea rdx, [rel s_reset]
    mov ecx, 5
    call fm_type_is
.ret:
    pop rbx
    ret

; fm_emit_value_attr(): emit (name, value attribute or "") for node ctx.C_NODE.
fm_emit_value_attr:
    push rbx
    mov rdi, r12
    mov esi, [r15 + C_NODE]
    lea rdx, [rel s_value]
    mov ecx, 5
    call fm_attr_or_empty
    mov rsi, rdx
    mov rdx, rcx
    call fm_emit
    pop rbx
    ret

; ----------------------------------------------------------------------------
; fm_form_of(rdi=doc, esi=node) -> eax = nearest <form> ancestor or -1
; ----------------------------------------------------------------------------
fm_form_of:
    mov rcx, [rdi + DOC_NODES_PTR]
.up:
    movsxd rax, esi
    shl rax, 7
    mov esi, [rcx + rax + NODE_PARENT]
    test esi, esi
    js .none
    movsxd rax, esi
    shl rax, 7
    cmp dword [rcx + rax + NODE_TAG_ID], TAG_FORM
    jne .up
    mov eax, esi
    ret
.none:
    mov eax, -1
    ret

; ----------------------------------------------------------------------------
; fm_uncheck(rdi=doc, esi=node): remove the "checked" attribute.
; ----------------------------------------------------------------------------
fm_uncheck:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, esi
    shl rcx, 7
    lea r12, [rax + rcx + NODE_FIRST_ATTR]      ; link to patch
.lp:
    mov r13d, [r12]
    test r13d, r13d
    js .ret
    mov rax, [rbx + DOC_ATTRS_PTR]
    movsxd rcx, r13d
    shl rcx, 5
    add rax, rcx
    push rax
    mov rdi, [rax + ATTR_NAME_PTR]
    mov esi, [rax + ATTR_NAME_LEN]
    lea rdx, [rel s_checked]
    mov ecx, 7
    call str_eq_ci
    pop rcx
    test eax, eax
    jnz .unlink
    lea r12, [rcx + ATTR_NEXT]
    jmp .lp
.unlink:
    mov eax, [rcx + ATTR_NEXT]
    mov [r12], eax
    mov dword [rbx + DOC_DIRTY], 1
.ret:
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; form_radio_select(rdi=doc, esi=node): check a radio button and uncheck the
; other radios of its group (same name, same form owner).
; ----------------------------------------------------------------------------
form_radio_select:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48                 ; [0]=name ptr [8]=name len [16]=cur
    mov r12, rdi
    mov r13d, esi
    mov rdi, r12
    mov esi, r13d
    lea rdx, [rel s_name]
    mov ecx, 4
    call fm_attr
    test eax, eax
    jz .set
    test rcx, rcx
    jz .set
    mov [rsp], rdx
    mov [rsp + 8], rcx
    mov rdi, r12
    mov esi, r13d
    call fm_form_of
    mov r14d, eax               ; form owner of the clicked radio
    mov eax, r13d                ; climb to the root of the tree
.top:
    movsxd rcx, eax
    shl rcx, 7
    add rcx, [r12 + DOC_NODES_PTR]
    mov ecx, [rcx + NODE_PARENT]
    test ecx, ecx
    js .top_done
    mov eax, ecx
    jmp .top
.top_done:
    mov r15d, eax               ; root
    mov [rsp + 16], eax
.walk:
    mov rdi, r12
    mov esi, [rsp + 16]
    mov edx, r15d
    call fm_next
    test eax, eax
    js .set
    mov [rsp + 16], eax
    cmp eax, r13d
    je .walk
    movsxd rbx, eax
    shl rbx, 7
    add rbx, [r12 + DOC_NODES_PTR]
    cmp dword [rbx + NODE_TYPE], NODE_ELEMENT
    jne .walk
    cmp dword [rbx + NODE_TAG_ID], TAG_INPUT
    jne .walk
    mov rdi, r12
    mov esi, [rsp + 16]
    lea rdx, [rel s_type]
    mov ecx, 4
    call fm_attr
    test eax, eax
    jz .walk
    mov rdi, rdx
    mov rsi, rcx
    lea rdx, [rel s_radio]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jz .walk
    mov rdi, r12
    mov esi, [rsp + 16]
    lea rdx, [rel s_name]
    mov ecx, 4
    call fm_attr
    test eax, eax
    jz .walk
    mov rdi, rdx
    mov rsi, rcx
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    call str_eq_ci
    test eax, eax
    jz .walk
    mov rdi, r12
    mov esi, [rsp + 16]
    call fm_form_of
    cmp eax, r14d
    jne .walk
    mov rdi, r12
    mov esi, [rsp + 16]
    call fm_uncheck
    jmp .walk
.set:
    mov rdi, r12
    mov esi, r13d
    lea rdx, [rel s_checked]
    mov ecx, 7
    call fm_attr
    test eax, eax
    jnz .ret
    mov rdi, r12
    mov esi, r13d
    lea rdx, [rel s_checked]
    mov ecx, 7
    lea r8, [rel s_checked]
    mov r9d, 7
    call dom_set_attr
.ret:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; fm_put_str(rsi=src, rdx=len): append bytes; a full buffer aborts the submit.
; ----------------------------------------------------------------------------
fm_put_str:
    mov rax, [r15 + C_LEN]
    add rax, rdx
    cmp rax, [r15 + C_CAP]
    ja .ovf
    push rdx
    mov rdi, [r15 + C_BUF]
    add rdi, [r15 + C_LEN]
    call mem_copy
    pop rdx
    add [r15 + C_LEN], rdx
    ret
.ovf:
    mov dword [r15 + C_ABORT], 1
    ret

; fm_put_esc(rsi=src, rdx=len): append a name/filename for a Content-Disposition
; header: " CR LF become %22 %0D %0A.
fm_put_esc:
    push rbx
    push r12
    push r13
    mov rbx, rsi
    mov r12, rdx
.l:
    test r12, r12
    jz .d
    movzx eax, byte [rbx]
    lea rsi, [rel e_q]
    cmp al, '"'
    je .esc
    lea rsi, [rel e_cr]
    cmp al, 13
    je .esc
    lea rsi, [rel e_lf]
    cmp al, 10
    je .esc
    mov rsi, rbx
    mov edx, 1
    jmp .put
.esc:
    mov edx, 3
.put:
    call fm_put_str
    inc rbx
    dec r12
    jmp .l
.d:
    pop r13
    pop r12
    pop rbx
    ret

; fm_mp_head(): "--boundary CRLF Content-Disposition: form-data; name=\"" + name
fm_mp_head:
    push rbx
    lea rsi, [rel s_dd]
    mov edx, 2
    call fm_put_str
    lea rsi, [r15 + C_BOUND]
    mov edx, BOUND_LEN
    call fm_put_str
    lea rsi, [rel s_crlf]
    mov edx, 2
    call fm_put_str
    lea rsi, [rel s_cd]
    mov edx, s_cd_len
    call fm_put_str
    mov rsi, [r15 + C_NAME]
    mov rdx, [r15 + C_NAMEL]
    call fm_put_esc
    pop rbx
    ret

; fm_basename(rsi=path, rdx=len) -> rsi, rdx = part after the last '/'
fm_basename:
    mov rcx, rdx
.l:
    test rcx, rcx
    jz .ret
    cmp byte [rsi + rcx - 1], '/'
    je .cut
    dec rcx
    jmp .l
.cut:
    add rsi, rcx
    sub rdx, rcx
.ret:
    ret

; fm_mime(rdi=file name, rsi=len) -> rax=ptr, rdx=len of the media type
fm_mime:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov r13, rdi
    mov r14, rsi
    mov rcx, r14
.d:
    test rcx, rcx
    jz .def
    dec rcx
    cmp byte [r13 + rcx], '.'
    jne .d
    lea rbx, [r13 + rcx + 1]
    mov r12, r14
    sub r12, rcx
    dec r12
    jz .def
    lea r13, [rel mime_tab]
.t:
    cmp byte [r13], 0
    je .def
    mov rdi, r13
    call str_len
    mov r14, rax
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, r14
    call str_eq_ci
    lea r13, [r13 + r14 + 1]
    test eax, eax
    jnz .hit
    mov rdi, r13
    call str_len
    lea r13, [r13 + rax + 1]
    jmp .t
.hit:
    mov rdi, r13
    call str_len
    mov rdx, rax
    mov rax, r13
    jmp .ret
.def:
    lea rax, [rel s_octet]
    mov edx, s_octet_len
.ret:
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; fm_file_hdr(rsi=file name, rdx=len): headers of a file part (up to the blank line)
fm_file_hdr:
    push rbx
    push r12
    push r13
    mov rbx, rsi
    mov r12, rdx
    call fm_mp_head
    lea rsi, [rel s_fn]
    mov edx, s_fn_len
    call fm_put_str
    mov rsi, rbx
    mov rdx, r12
    call fm_put_esc
    lea rsi, [rel s_ctype_hdr]
    mov edx, s_ctype_hdr_len
    call fm_put_str
    mov rdi, rbx
    mov rsi, r12
    call fm_mime
    mov rsi, rax
    call fm_put_str
    lea rsi, [rel s_crlf2]
    mov edx, 4
    call fm_put_str
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; fm_emit_file(r14=node ptr): multipart part for an <input type=file>.
; No file chosen: empty filename, application/octet-stream, no data.
; File chosen: bytes are read from disk (at most FM_FILE_MAX = 8 MiB). If the
; file cannot be opened, read or is larger, C_ABORT is set and no request is sent.
; ----------------------------------------------------------------------------
fm_emit_file:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 168                ; [0]=fd, stat buffer at +16
    mov rdi, r14
    call fm_file_lookup
    test rax, rax
    jnz .have
    lea rsi, [rel s_empty]
    xor edx, edx
    call fm_file_hdr
    jmp .crlf
.have:
    mov rbx, rax
    mov edi, AT_FDCWD
    lea rsi, [rbx + FS_PATH]
    xor edx, edx
    xor ecx, ecx
    call sys_openat
    test rax, rax
    js .err
    mov r12d, eax
    mov edi, r12d
    lea rsi, [rsp + 16]
    call sys_fstat
    test rax, rax
    js .close_err
    mov r13, [rsp + 16 + STAT_ST_SIZE]
    cmp r13, FM_FILE_MAX
    ja .close_err               ; also catches a negative size
    mov rax, [r15 + C_CAP]
    sub rax, [r15 + C_LEN]
    sub rax, 4096               ; room for the part headers and the trailer
    jbe .close_err
    cmp rax, r13
    jb .close_err
    lea rsi, [rbx + FS_PATH]
    mov rdx, [rbx + FS_PLEN]
    call fm_basename
    call fm_file_hdr
    test r13, r13
    jz .read_done
    mov edi, r12d
    mov rsi, [r15 + C_BUF]
    add rsi, [r15 + C_LEN]
    mov rdx, r13
    call sys_read_full
    test rax, rax
    js .close_err
    add [r15 + C_LEN], rax
.read_done:
    mov edi, r12d
    call sys_close
.crlf:
    lea rsi, [rel s_crlf]
    mov edx, 2
    call fm_put_str
    jmp .ret
.close_err:
    mov edi, r12d
    call sys_close
.err:
    mov dword [r15 + C_ABORT], 1
.ret:
    add rsp, 168
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; File table: the path of the file chosen for an <input type=file>, keyed by the
; node's address. Only form_set_file writes it (MCP type, CDP
; DOM.setFileInputFiles). Page script cannot change it. It is emptied on navigation.
; ----------------------------------------------------------------------------
; fm_file_lookup(rdi=node ptr) -> rax = entry or 0
fm_file_lookup:
    lea rax, [rel g_fsel]
    xor ecx, ecx
.l:
    cmp rdi, [rax + FS_PTR]
    je .ret
    add rax, FS_SIZE
    inc ecx
    cmp ecx, FS_MAX
    jb .l
    xor eax, eax
.ret:
    ret

; form_files_reset()
form_files_reset:
    lea rax, [rel g_fsel]
    xor ecx, ecx
.l:
    mov qword [rax + FS_PTR], 0
    add rax, FS_SIZE
    inc ecx
    cmp ecx, FS_MAX
    jb .l
    ret

; form_set_file(rdi=node ptr, rsi=path, rdx=len) -> eax=1 ok, 0 table full.
; len 0 clears the choice.
form_set_file:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov eax, 255
    cmp r14, rax
    cmova r14, rax
    lea rbx, [rel g_fsel]
    xor ecx, ecx
    xor r8d, r8d                ; first free slot
.scan:
    cmp ecx, FS_MAX
    jae .new
    imul rax, rcx, FS_SIZE
    lea rdx, [rbx + rax]
    mov rax, [rdx + FS_PTR]
    cmp rax, r12
    je .found
    test rax, rax
    jnz .nx
    test r8, r8
    jnz .nx
    mov r8, rdx
.nx:
    inc ecx
    jmp .scan
.new:
    test r8, r8
    jz .fail
    mov rdx, r8
.found:
    mov rbx, rdx
    test r14, r14
    jz .clear
    mov [rbx + FS_PTR], r12
    mov [rbx + FS_PLEN], r14
    lea rdi, [rbx + FS_PATH]
    mov rsi, r13
    mov rdx, r14
    call mem_copy
    mov byte [rbx + FS_PATH + r14], 0
    ; label "Choose File - <name>"
    lea rdi, [rbx + FS_LABEL]
    lea rsi, [rel s_label_pre]
    mov edx, s_label_pre_len
    call mem_copy
    lea rsi, [rbx + FS_PATH]
    mov rdx, r14
    call fm_basename
    lea rdi, [rbx + FS_LABEL + s_label_pre_len]
    mov r13, rdx
    call mem_copy
    add r13, s_label_pre_len
    mov [rbx + FS_LLEN], r13
    mov eax, 1
    jmp .ret
.clear:
    mov qword [rbx + FS_PTR], 0
    mov eax, 1
    jmp .ret
.fail:
    xor eax, eax
.ret:
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; form_file_label(rdi=node ptr) -> rax=ptr, rdx=len: text of the file control
form_file_label:
    call fm_file_lookup
    test rax, rax
    jz .none
    mov rdx, [rax + FS_LLEN]
    add rax, FS_LABEL
    ret
.none:
    lea rax, [rel s_nofile]
    mov edx, s_nofile_len
    ret

; form_note_typed(rdi=doc, esi=node, rdx=text, rcx=len): text typed into a node
; (MCP assemblium_type). For <input type=file> the text is the file path.
form_note_typed:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx
    mov r14, rcx
    test esi, esi
    js .ret
    cmp esi, [rbx + DOC_NODE_COUNT]
    jae .ret
    movsxd rax, esi
    shl rax, 7
    add rax, [rbx + DOC_NODES_PTR]
    cmp dword [rax + NODE_TAG_ID], TAG_INPUT
    jne .ret
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_type]
    mov ecx, 4
    call fm_attr
    test eax, eax
    jz .ret
    mov rdi, rdx
    mov rsi, rcx
    lea rdx, [rel s_file]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jz .ret
    movsxd rdi, r12d
    shl rdi, 7
    add rdi, [rbx + DOC_NODES_PTR]
    mov rsi, r13
    mov rdx, r14
    call form_set_file
.ret:
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
