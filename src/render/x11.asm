; src/render/x11.asm - Raw X11 Wire Protocol Client (Unix Domain Socket)
; Zero libX11, zero libxcb, zero libc. Pure x86-64 NASM Assembly.

%include "syscall.inc"
%include "abi.inc"

extern sys_socket, sys_connect, sys_openat, sys_read, sys_close, sys_poll
extern sys_write_all, sys_read_full, sys_now_us
extern mem_alloc_pages, mem_free_pages, mem_copy, mem_zero
extern str_len, str_ncmp
extern clipboard_local_get

section .rodata
env_display:        db "DISPLAY=", 0
env_xauth:          db "XAUTHORITY=", 0
env_home:           db "HOME=", 0
x11_sock_prefix:    db "/tmp/.X11-unix/X", 0
xauth_suffix:       db "/.Xauthority", 0
mit_cookie_name:    db "MIT-MAGIC-COOKIE-1", 0
atom_wm_protocols:  db "WM_PROTOCOLS"
atom_wm_delete:     db "WM_DELETE_WINDOW"
default_title:      db "Assemblium"
atom_clip_s:        db "CLIPBOARD"
atom_primary_s:     db "PRIMARY"
atom_targets_s:     db "TARGETS"
atom_utf8_s:        db "UTF8_STRING"
atom_text_s:        db "TEXT"
atom_tplain_s:      db "text/plain"
atom_tplain_u8_s:   db "text/plain;charset=utf-8"
atom_prop_s:        db "ASSEMBLIUM_SELECTION"

section .bss
align 4
g_x11_fd:           resd 1
g_x11_win:          resd 1
g_atom_clipboard:   resd 1
g_atom_primary:     resd 1
g_atom_targets:     resd 1
g_atom_utf8:        resd 1
g_atom_text:        resd 1
g_atom_tplain:      resd 1
g_atom_tplain_u8:   resd 1
g_atom_prop:        resd 1
g_x11_own_clip:     resd 1
g_x11_own_primary:  resd 1
align 16
g_x11_serv_buf:     resb 16416

section .text

global x11_connect, x11_set_title, x11_present, x11_poll_event, x11_close
global x11_clipboard_set, x11_clipboard_get

; ============================================================================
; Internal helper: x11_intern_atom(rdi=x11_ptr, rsi=name_ptr, rdx=name_len) -> eax = atom (0 on err)
; ============================================================================
x11_intern_atom:
    push rbx
    push r12
    push r13
    sub rsp, 128                ; [rsp..rsp+63]=req, [rsp+64..rsp+95]=reply

    mov rbx, rdi                ; x11_ptr
    mov r12, rsi                ; name_ptr
    mov r13, rdx                ; name_len
    cmp r13, 48
    ja .err

    ; Zero request buffer
    mov rdi, rsp
    mov esi, 64
    call mem_zero

    ; padded = (name_len + 3) & ~3
    lea rax, [r13 + 3]
    and rax, ~3
    lea rcx, [rax + 8]          ; total bytes
    mov rdx, rcx
    shr rdx, 2                  ; dwords

    mov byte [rsp], 16          ; InternAtom opcode
    mov byte [rsp + 1], 0       ; only_if_exists = False
    mov [rsp + 2], dx           ; req len in dwords
    mov [rsp + 4], r13w         ; name_len

    push rcx
    lea rdi, [rsp + 8 + 8]      ; rsp + 8 (adjusted for push)
    mov rsi, r12
    mov rdx, r13
    call mem_copy
    pop rdx                     ; total req bytes

    mov edi, [rbx + X11_FD]
    mov rsi, rsp
    call sys_write_all
    test rax, rax
    js .err

    ; Read 32-byte reply
    mov edi, [rbx + X11_FD]
    lea rsi, [rsp + 64]
    mov edx, 32
    call sys_read_full
    cmp rax, 32
    jne .err
    cmp byte [rsp + 64], 1      ; Reply type == 1
    jne .err
    mov eax, [rsp + 64 + 8]     ; atom
    add rsp, 128
    pop r13
    pop r12
    pop rbx
    ret
.err:
    xor eax, eax
    add rsp, 128
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; x11_connect(rdi=x11_ptr, rsi=width, rdx=height, rcx=envp) -> rax (0 ok, -1 err)
; ============================================================================
; Stack frame (rbp-based; rbx, r12..r15 at [rbp-8..rbp-40]):
%define XC_X11          48      ; qword  (-48..-41)
%define XC_WIDTH        52      ; dword  (-52..-49)
%define XC_HEIGHT       56      ; dword  (-56..-53)
%define XC_ENVP         64      ; qword  (-64..-57)
%define XC_DISP_ENV     72      ; qword (value after DISPLAY=)
%define XC_XAUTH_ENV    80      ; qword (value after XAUTHORITY=)
%define XC_HOME_ENV     88      ; qword (value after HOME=)
%define XC_DISP_NUM     104     ; 16 bytes: display number ASCII (e.g. "0", "99")
%define XC_DISP_NLEN    108     ; dword
%define XC_AUTH_DLEN    112     ; dword (0 or cookie len)
%define XC_AUTH_DATA    176     ; 64 bytes: cookie bytes
%define XC_SOCKADDR     304     ; 112 bytes: sockaddr_un (2 + 108 + pad)
%define XC_PATHBUF      560     ; 256 bytes: xauth file path
%define XC_REQBUF       688     ; 128 bytes: setup/window/gc request scratch
%define XC_XAUTHBUF     4784    ; 4096 bytes: .Xauthority file content
%define XC_FRAME_SZ     4760    ; rsp = rbp - 4800 (16-byte aligned)

x11_connect:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, XC_FRAME_SZ

    mov [rbp - XC_X11], rdi
    mov [rbp - XC_WIDTH], esi
    mov [rbp - XC_HEIGHT], edx
    mov [rbp - XC_ENVP], rcx

    ; Zero X11State and set FD = -1
    push rsi
    mov rsi, X11_SIZE
    call mem_zero
    pop rsi
    mov rbx, [rbp - XC_X11]
    mov dword [rbx + X11_FD], -1
    mov dword [rel g_x11_fd], -1
    mov dword [rel g_x11_win], 0
    mov dword [rel g_x11_own_clip], 0
    mov dword [rel g_x11_own_primary], 0
    mov eax, [rbp - XC_WIDTH]
    mov [rbx + X11_WIDTH], eax
    mov eax, [rbp - XC_HEIGHT]
    mov [rbx + X11_HEIGHT], eax

    xor eax, eax
    mov [rbp - XC_DISP_ENV], rax
    mov [rbp - XC_XAUTH_ENV], rax
    mov [rbp - XC_HOME_ENV], rax
    mov dword [rbp - XC_AUTH_DLEN], 0

    ; 1. Scan envp for DISPLAY=, XAUTHORITY=, HOME=
    mov r12, [rbp - XC_ENVP]
    test r12, r12
    jz .env_done
.env_loop:
    mov r13, [r12]
    test r13, r13
    jz .env_done

    mov rdi, r13
    lea rsi, [rel env_display]
    mov edx, 8
    call str_ncmp
    test rax, rax
    jnz .chk_xauth_env
    lea rax, [r13 + 8]
    mov [rbp - XC_DISP_ENV], rax
    jmp .env_next

.chk_xauth_env:
    mov rdi, r13
    lea rsi, [rel env_xauth]
    mov edx, 11
    call str_ncmp
    test rax, rax
    jnz .chk_home_env
    lea rax, [r13 + 11]
    mov [rbp - XC_XAUTH_ENV], rax
    jmp .env_next

.chk_home_env:
    mov rdi, r13
    lea rsi, [rel env_home]
    mov edx, 5
    call str_ncmp
    test rax, rax
    jnz .env_next
    lea rax, [r13 + 5]
    mov [rbp - XC_HOME_ENV], rax

.env_next:
    add r12, 8
    jmp .env_loop
.env_done:

    ; 2. Parse display number from DISPLAY (default "0")
    mov byte [rbp - XC_DISP_NUM], '0'
    mov byte [rbp - XC_DISP_NUM + 1], 0
    mov dword [rbp - XC_DISP_NLEN], 1

    mov r12, [rbp - XC_DISP_ENV]
    test r12, r12
    jz .disp_parsed
    ; Find ':'
.find_colon:
    movzx eax, byte [r12]
    test al, al
    jz .disp_parsed
    cmp al, ':'
    je .got_colon
    inc r12
    jmp .find_colon
.got_colon:
    inc r12
    ; Copy digits up to '.' or NUL (max 10 digits)
    xor ecx, ecx
    lea r13, [rbp - XC_DISP_NUM]
.copy_dnum:
    cmp ecx, 10
    jae .dnum_end
    movzx eax, byte [r12 + rcx]
    cmp al, '0'
    jb .dnum_end
    cmp al, '9'
    ja .dnum_end
    mov [r13 + rcx], al
    inc ecx
    jmp .copy_dnum
.dnum_end:
    test ecx, ecx
    jz .disp_parsed
    mov byte [r13 + rcx], 0
    mov [rbp - XC_DISP_NLEN], ecx
.disp_parsed:

    ; 3. Try loading MIT-MAGIC-COOKIE-1 from $XAUTHORITY or $HOME/.Xauthority
    mov r12, [rbp - XC_XAUTH_ENV]
    test r12, r12
    jnz .open_xauth
    mov r13, [rbp - XC_HOME_ENV]
    test r13, r13
    jz .xauth_done
    ; Build "$HOME/.Xauthority" in XC_PATHBUF
    mov rdi, r13
    call str_len
    cmp rax, 230
    ja .xauth_done
    mov r14, rax
    lea rdi, [rbp - XC_PATHBUF]
    mov rsi, r13
    mov rdx, r14
    call mem_copy
    lea rdi, [rbp - XC_PATHBUF]
    add rdi, r14
    lea rsi, [rel xauth_suffix]
    mov edx, 13                 ; includes NUL
    call mem_copy
    lea r12, [rbp - XC_PATHBUF]

.open_xauth:
    mov edi, AT_FDCWD
    mov rsi, r12
    xor edx, edx                ; O_RDONLY
    xor ecx, ecx
    call sys_openat
    test rax, rax
    js .xauth_done
    mov r12, rax                ; xauth fd
    mov rdi, r12
    lea rsi, [rbp - XC_XAUTHBUF]
    mov edx, 4096
    call sys_read
    mov r13, rax                ; bytes read
    mov rdi, r12
    call sys_close
    test r13, r13
    jle .xauth_done

    ; Parse Xauthority records: family(be16), addr(be16+bytes), num(be16+bytes),
    ;                           name(be16+bytes), data(be16+bytes)
    lea r14, [rbp - XC_XAUTHBUF]
    xor r15, r15                ; pos
.xa_loop:
    lea rax, [r15 + 2]
    cmp rax, r13
    ja .xauth_done
    movzx eax, word [r14 + r15]
    xchg al, ah                 ; family (be16)
    mov r8d, eax                ; r8d = family
    add r15, 2

    ; addr
    lea rax, [r15 + 2]
    cmp rax, r13
    ja .xauth_done
    movzx eax, word [r14 + r15]
    xchg al, ah
    add r15, 2
    add r15, rax                ; skip addr
    cmp r15, r13
    ja .xauth_done

    ; num
    lea rax, [r15 + 2]
    cmp rax, r13
    ja .xauth_done
    movzx eax, word [r14 + r15]
    xchg al, ah
    add r15, 2
    lea r9, [r14 + r15]         ; num_ptr
    mov r10, rax                ; num_len
    add r15, rax
    cmp r15, r13
    ja .xauth_done

    ; name
    lea rax, [r15 + 2]
    cmp rax, r13
    ja .xauth_done
    movzx eax, word [r14 + r15]
    xchg al, ah
    add r15, 2
    lea r11, [r14 + r15]        ; name_ptr
    mov rcx, rax                ; name_len
    add r15, rax
    cmp r15, r13
    ja .xauth_done

    ; data
    lea rax, [r15 + 2]
    cmp rax, r13
    ja .xauth_done
    movzx eax, word [r14 + r15]
    xchg al, ah
    add r15, 2
    lea rdx, [r14 + r15]        ; data_ptr
    mov rsi, rax                ; data_len
    add r15, rax
    cmp r15, r13
    ja .xauth_done

    ; Check name == "MIT-MAGIC-COOKIE-1" (len 18) and data_len <= 64
    cmp rcx, 18
    jne .xa_loop
    cmp rsi, 64
    ja .xa_loop
    push rsi
    push rdx
    push r8
    push r9
    push r10
    mov rdi, r11
    lea rsi, [rel mit_cookie_name]
    mov edx, 18
    call str_ncmp
    pop r10
    pop r9
    pop r8
    pop rdx
    pop rsi
    test rax, rax
    jnz .xa_loop

    ; Match display number: accept if num_len==0 or family==0xFFFF or num==disp_num
    test r10, r10
    jz .xa_match
    cmp r8d, 0xFFFF
    je .xa_match
    mov eax, [rbp - XC_DISP_NLEN]
    cmp r10, rax
    jne .xa_loop
    push rsi
    push rdx
    mov rdi, r9
    lea rsi, [rbp - XC_DISP_NUM]
    mov rdx, r10
    call str_ncmp
    pop rdx
    pop rsi
    test rax, rax
    jnz .xa_loop

.xa_match:
    mov [rbp - XC_AUTH_DLEN], esi
    lea rdi, [rbp - XC_AUTH_DATA]
    mov rcx, rsi
    mov rsi, rdx
    mov rdx, rcx
    call mem_copy
.xauth_done:

    ; 4. Connect AF_UNIX socket to /tmp/.X11-unix/X<disp_num>
    mov edi, AF_UNIX
    mov esi, SOCK_STREAM
    xor edx, edx
    call sys_socket
    test rax, rax
    js .fail
    mov [rbx + X11_FD], eax
    mov [rel g_x11_fd], eax

    lea rdi, [rbp - XC_SOCKADDR]
    mov esi, 112
    call mem_zero
    mov word [rbp - XC_SOCKADDR], AF_UNIX
    lea rdi, [rbp - XC_SOCKADDR + 2]
    lea rsi, [rel x11_sock_prefix]
    mov edx, 16                 ; "/tmp/.X11-unix/X"
    call mem_copy
    lea rdi, [rbp - XC_SOCKADDR + 2 + 16]
    lea rsi, [rbp - XC_DISP_NUM]
    mov edx, [rbp - XC_DISP_NLEN]
    inc edx                     ; include NUL
    call mem_copy

    mov edi, [rbx + X11_FD]
    lea rsi, [rbp - XC_SOCKADDR]
    mov edx, [rbp - XC_DISP_NLEN]
    add edx, 2 + 16 + 1
    call sys_connect
    test rax, rax
    js .fail

    ; 5. Send X11 connection setup request
    lea rdi, [rbp - XC_REQBUF]
    mov esi, 128
    call mem_zero

    lea r12, [rbp - XC_REQBUF]
    mov byte [r12], 'l'         ; LSB-first
    mov byte [r12 + 1], 0
    mov word [r12 + 2], 11      ; protocol major 11
    mov word [r12 + 4], 0       ; protocol minor 0

    mov r13d, [rbp - XC_AUTH_DLEN]
    test r13d, r13d
    jz .no_auth_req
    mov word [r12 + 6], 18      ; auth_name_len
    mov [r12 + 8], r13w         ; auth_data_len
    ; Copy "MIT-MAGIC-COOKIE-1" (padded to 20 bytes)
    lea rdi, [r12 + 12]
    lea rsi, [rel mit_cookie_name]
    mov edx, 18
    call mem_copy
    ; Copy auth data at offset 12 + 20 = 32
    lea rdi, [r12 + 32]
    lea rsi, [rbp - XC_AUTH_DATA]
    mov edx, r13d
    call mem_copy
    ; Total bytes = 32 + ((r13d + 3) & ~3)
    lea rdx, [r13 + 3]
    and rdx, ~3
    add rdx, 32
    jmp .send_setup
.no_auth_req:
    mov edx, 12
.send_setup:
    mov edi, [rbx + X11_FD]
    mov rsi, r12
    call sys_write_all
    test rax, rax
    js .fail

    ; 6. Read 8-byte setup reply header
    mov edi, [rbx + X11_FD]
    lea rsi, [rbp - XC_REQBUF]
    mov edx, 8
    call sys_read_full
    cmp rax, 8
    jne .fail
    cmp byte [rbp - XC_REQBUF], 1   ; status == Success (1)
    jne .fail

    movzx r13d, word [rbp - XC_REQBUF + 6]  ; additional_words
    shl r13, 2                  ; add_bytes = additional_words * 4
    cmp r13, 64
    jb .fail
    ; Allocate temp buffer for setup body
    mov r14, r13
    add r14, 4095
    and r14, ~4095
    mov rdi, r14
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov r12, rax                ; setup_body ptr

    mov edi, [rbx + X11_FD]
    mov rsi, r12
    mov rdx, r13
    call sys_read_full
    cmp rax, r13
    jne .fail_free_setup

    ; Parse setup body
    mov eax, [r12 + 4]
    mov [rbx + X11_RES_BASE], eax
    mov eax, [r12 + 8]
    mov [rbx + X11_RES_MASK], eax
    movzx eax, word [r12 + 18]
    mov [rbx + X11_MAX_REQ_LEN], eax
    movzx eax, byte [r12 + 26]
    mov [rbx + X11_MIN_KEYCODE], eax
    movzx eax, byte [r12 + 27]
    mov [rbx + X11_MAX_KEYCODE], eax

    ; Locate Screen 0: 32 + pad4(vendor_len) + num_formats * 8
    movzx eax, word [r12 + 16]  ; vendor_len
    add eax, 3
    and eax, ~3
    movzx ecx, byte [r12 + 21]  ; num_formats
    shl ecx, 3
    lea rax, [rax + rcx + 32]
    lea rcx, [rax + 40]
    cmp rcx, r13
    ja .fail_free_setup

    mov edx, [r12 + rax]        ; root window
    mov [rbx + X11_ROOT_WIN], edx
    mov edx, [r12 + rax + 32]   ; root visual
    mov [rbx + X11_ROOT_VISUAL], edx
    movzx edx, byte [r12 + rax + 38] ; root depth
    mov [rbx + X11_ROOT_DEPTH], edx

    ; Free setup body
    mov rdi, r12
    mov rsi, r14
    call mem_free_pages

    ; 7. GetKeyboardMapping (opcode 101)
    lea r12, [rbp - XC_REQBUF]
    mov byte [r12], 101
    mov byte [r12 + 1], 0
    mov word [r12 + 2], 2       ; 8 bytes = 2 dwords
    mov eax, [rbx + X11_MIN_KEYCODE]
    mov [r12 + 4], al
    mov ecx, [rbx + X11_MAX_KEYCODE]
    sub ecx, eax
    inc ecx                     ; count = max - min + 1
    mov [r12 + 5], cl
    mov word [r12 + 6], 0

    mov edi, [rbx + X11_FD]
    mov rsi, r12
    mov edx, 8
    call sys_write_all
    test rax, rax
    js .fail

    ; Read 32-byte GetKeyboardMapping reply header
    mov edi, [rbx + X11_FD]
    mov rsi, r12
    mov edx, 32
    call sys_read_full
    cmp rax, 32
    jne .fail
    cmp byte [r12], 1
    jne .fail
    movzx eax, byte [r12 + 1]   ; keysyms_per_keycode
    mov [rbx + X11_KEYSYMS_PER_CODE], eax
    mov r13d, [r12 + 4]         ; reply_words
    shl r13, 2                  ; keymap_bytes
    test r13, r13
    jz .skip_keymap
    mov r14, r13
    add r14, 4095
    and r14, ~4095
    mov rdi, r14
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rbx + X11_KEYMAP_PTR], rax
    mov [rbx + X11_KEYMAP_SIZE], r14
    mov edi, [rbx + X11_FD]
    mov rsi, rax
    mov rdx, r13
    call sys_read_full
    cmp rax, r13
    jne .fail
.skip_keymap:

    ; 8. Intern WM_PROTOCOLS & WM_DELETE_WINDOW
    mov rdi, rbx
    lea rsi, [rel atom_wm_protocols]
    mov edx, 12
    call x11_intern_atom
    mov [rbx + X11_WM_PROTOCOLS], eax

    mov rdi, rbx
    lea rsi, [rel atom_wm_delete]
    mov edx, 16
    call x11_intern_atom
    mov [rbx + X11_WM_DELETE_WIN], eax

    ; Clipboard / selection atoms
    mov rdi, rbx
    lea rsi, [rel atom_clip_s]
    mov edx, 9
    call x11_intern_atom
    mov [rel g_atom_clipboard], eax

    mov rdi, rbx
    lea rsi, [rel atom_primary_s]
    mov edx, 7
    call x11_intern_atom
    mov [rel g_atom_primary], eax

    mov rdi, rbx
    lea rsi, [rel atom_targets_s]
    mov edx, 7
    call x11_intern_atom
    mov [rel g_atom_targets], eax

    mov rdi, rbx
    lea rsi, [rel atom_utf8_s]
    mov edx, 11
    call x11_intern_atom
    mov [rel g_atom_utf8], eax

    mov rdi, rbx
    lea rsi, [rel atom_text_s]
    mov edx, 4
    call x11_intern_atom
    mov [rel g_atom_text], eax

    mov rdi, rbx
    lea rsi, [rel atom_tplain_s]
    mov edx, 10
    call x11_intern_atom
    mov [rel g_atom_tplain], eax

    mov rdi, rbx
    lea rsi, [rel atom_tplain_u8_s]
    mov edx, 24
    call x11_intern_atom
    mov [rel g_atom_tplain_u8], eax

    mov rdi, rbx
    lea rsi, [rel atom_prop_s]
    mov edx, 20
    call x11_intern_atom
    mov [rel g_atom_prop], eax

    ; 9. CreateWindow (opcode 1)
    mov eax, [rbx + X11_RES_BASE]
    or eax, 1
    mov [rbx + X11_WIN_ID], eax
    mov [rel g_x11_win], eax

    lea r12, [rbp - XC_REQBUF]
    mov rdi, r12
    mov esi, 40
    call mem_zero
    mov byte [r12], 1           ; CreateWindow
    mov byte [r12 + 1], 0       ; CopyFromParent depth
    mov word [r12 + 2], 10      ; 40 bytes = 10 dwords
    mov eax, [rbx + X11_WIN_ID]
    mov [r12 + 4], eax
    mov eax, [rbx + X11_ROOT_WIN]
    mov [r12 + 8], eax
    mov word [r12 + 12], 0      ; x
    mov word [r12 + 14], 0      ; y
    mov eax, [rbx + X11_WIDTH]
    mov [r12 + 16], ax
    mov eax, [rbx + X11_HEIGHT]
    mov [r12 + 18], ax
    mov word [r12 + 20], 0      ; border_width
    mov word [r12 + 22], 1      ; InputOutput
    mov dword [r12 + 24], 0     ; CopyFromParent visual
    mov dword [r12 + 28], 0x00000802    ; CWBackPixel(0x2) | CWEventMask(0x800)
    mov dword [r12 + 32], 0x001E242B    ; back_pixel
    ; EventMask: KeyPress(1) | ButtonPress(4) | ButtonRelease(8) | PointerMotion(0x40) |
    ;            Button1Motion(0x100) | Exposure(0x8000) | StructureNotify(0x20000)
    mov dword [r12 + 36], 0x0002814D

    mov edi, [rbx + X11_FD]
    mov rsi, r12
    mov edx, 40
    call sys_write_all
    test rax, rax
    js .fail

    ; 10. Set WM_PROTOCOLS = [WM_DELETE_WINDOW] via ChangeProperty (opcode 18)
    cmp dword [rbx + X11_WM_PROTOCOLS], 0
    je .skip_wm_proto
    cmp dword [rbx + X11_WM_DELETE_WIN], 0
    je .skip_wm_proto
    mov byte [r12], 18          ; ChangeProperty
    mov byte [r12 + 1], 0       ; Replace
    mov word [r12 + 2], 7       ; 28 bytes = 7 dwords
    mov eax, [rbx + X11_WIN_ID]
    mov [r12 + 4], eax
    mov eax, [rbx + X11_WM_PROTOCOLS]
    mov [r12 + 8], eax
    mov dword [r12 + 12], 4     ; XA_ATOM
    mov byte [r12 + 16], 32     ; format = 32
    mov byte [r12 + 17], 0
    mov word [r12 + 18], 0
    mov dword [r12 + 20], 1     ; length = 1 atom
    mov eax, [rbx + X11_WM_DELETE_WIN]
    mov [r12 + 24], eax
    mov edi, [rbx + X11_FD]
    mov rsi, r12
    mov edx, 28
    call sys_write_all
.skip_wm_proto:

    ; Set default window title "Assemblium"
    mov rdi, rbx
    lea rsi, [rel default_title]
    mov edx, 10
    call x11_set_title

    ; 11. CreateGC (opcode 55)
    mov eax, [rbx + X11_RES_BASE]
    or eax, 2
    mov [rbx + X11_GC_ID], eax
    mov byte [r12], 55          ; CreateGC
    mov byte [r12 + 1], 0
    mov word [r12 + 2], 4       ; 16 bytes = 4 dwords
    mov [r12 + 4], eax          ; gcid
    mov eax, [rbx + X11_WIN_ID]
    mov [r12 + 8], eax          ; drawable
    mov dword [r12 + 12], 0     ; value_mask = 0
    mov edi, [rbx + X11_FD]
    mov rsi, r12
    mov edx, 16
    call sys_write_all
    test rax, rax
    js .fail

    ; 12. MapWindow (opcode 8)
    mov byte [r12], 8           ; MapWindow
    mov byte [r12 + 1], 0
    mov word [r12 + 2], 2       ; 8 bytes = 2 dwords
    mov eax, [rbx + X11_WIN_ID]
    mov [r12 + 4], eax
    mov edi, [rbx + X11_FD]
    mov rsi, r12
    mov edx, 8
    call sys_write_all
    test rax, rax
    js .fail

    xor eax, eax
    jmp .ret

.fail_free_setup:
    mov rdi, r12
    mov rsi, r14
    call mem_free_pages
.fail:
    mov rdi, rbx
    call x11_close
    mov rax, -1
.ret:
    add rsp, XC_FRAME_SZ
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; x11_set_title(rdi=x11_ptr, rsi=title_ptr, rdx=title_len)
; ============================================================================
x11_set_title:
    cmp dword [rdi + X11_FD], 0
    jl .ret_now
    test rsi, rsi
    jz .ret_now
    push rbx
    push r12
    push r13
    sub rsp, 288                ; 24-byte hdr + up to 240-byte title + pad

    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    cmp r13, 240
    jbe .len_ok
    mov r13, 240
.len_ok:
    mov rdi, rsp
    mov esi, 272
    call mem_zero

    lea rax, [r13 + 3]
    and rax, ~3                 ; padded title len
    lea rcx, [rax + 24]         ; total bytes
    mov rdx, rcx
    shr rdx, 2                  ; dwords

    mov byte [rsp], 18          ; ChangeProperty
    mov byte [rsp + 1], 0       ; Replace
    mov [rsp + 2], dx
    mov eax, [rbx + X11_WIN_ID]
    mov [rsp + 4], eax
    mov dword [rsp + 8], 39     ; XA_WM_NAME
    mov dword [rsp + 12], 31    ; XA_STRING
    mov byte [rsp + 16], 8      ; format = 8
    mov [rsp + 20], r13d        ; length

    push rcx
    lea rdi, [rsp + 24 + 8]
    mov rsi, r12
    mov rdx, r13
    call mem_copy
    pop rdx

    mov edi, [rbx + X11_FD]
    mov rsi, rsp
    call sys_write_all

    add rsp, 288
    pop r13
    pop r12
    pop rbx
.ret_now:
    ret

; ============================================================================
; x11_present(rdi=x11_ptr, rsi=fb_ptr) -> rax (0 ok, -1 err)
; Blits framebuffer via PutImage (opcode 72, ZPixmap) in horizontal strips.
; ============================================================================
x11_present:
    cmp dword [rdi + X11_FD], 0
    jl .err_early
    cmp qword [rsi + FB_PIXELS], 0
    je .err_early

    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 40                 ; [rsp..rsp+23]=PutImage hdr, [rsp+24]=strip_h, [rsp+28]=y

    mov rbx, rdi                ; x11_ptr
    mov r12, rsi                ; fb_ptr
    mov r13d, [r12 + FB_WIDTH]  ; w
    mov r14d, [r12 + FB_HEIGHT] ; h
    test r13d, r13d
    jle .ok
    test r14d, r14d
    jle .ok

    ; Compute max safe strip_h given X11_MAX_REQ_LEN (and u16 req len <= 65535 dwords)
    mov eax, [rbx + X11_MAX_REQ_LEN]
    test eax, eax
    jnz .max_ok
    mov eax, 16384
.max_ok:
    cmp eax, 65535
    jbe .max_u16
    mov eax, 65535
.max_u16:
    shl rax, 2                  ; max_req_bytes
    sub rax, 24                 ; minus PutImage header
    mov ecx, [r12 + FB_STRIDE]  ; bytes per row
    xor edx, edx
    div rcx                     ; rax = max_strip_h
    test rax, rax
    jnz .sh_nz
    mov eax, 1
.sh_nz:
    cmp eax, 16
    jbe .sh_ok
    mov eax, 16
.sh_ok:
    mov [rsp + 24], eax         ; strip_h
    xor r15d, r15d              ; y = 0

.strip_loop:
    cmp r15d, r14d
    jge .ok
    mov ebp, r14d
    sub ebp, r15d               ; rem = h - y
    cmp ebp, [rsp + 24]
    jbe .sh_use
    mov ebp, [rsp + 24]         ; sh = min(strip_h, h - y)
.sh_use:
    ; strip_bytes = sh * stride
    mov eax, [r12 + FB_STRIDE]
    imul rax, rbp               ; strip_bytes
    lea rcx, [rax + 24]
    shr rcx, 2                  ; req_len in dwords

    ; Fill 24-byte PutImage header
    mov byte [rsp], 72          ; PutImage opcode
    mov byte [rsp + 1], 2       ; format = ZPixmap
    mov [rsp + 2], cx           ; req_len
    mov edx, [rbx + X11_WIN_ID]
    mov [rsp + 4], edx
    mov edx, [rbx + X11_GC_ID]
    mov [rsp + 8], edx
    mov [rsp + 12], r13w        ; width
    mov [rsp + 14], bp          ; height = sh
    mov word [rsp + 16], 0      ; dst_x = 0
    mov [rsp + 18], r15w        ; dst_y = y
    mov byte [rsp + 20], 0      ; left_pad = 0
    mov dl, [rbx + X11_ROOT_DEPTH]
    mov [rsp + 21], dl          ; depth (24 or 32)
    mov word [rsp + 22], 0

    push rax                    ; save strip_bytes
    mov edi, [rbx + X11_FD]
    lea rsi, [rsp + 8]
    mov edx, 24
    call sys_write_all
    pop rdx                     ; strip_bytes
    test rax, rax
    js .fail

    ; Write pixel strip
    mov eax, [r12 + FB_STRIDE]
    imul rax, r15
    add rax, [r12 + FB_PIXELS]
    mov edi, [rbx + X11_FD]
    mov rsi, rax
    call sys_write_all
    test rax, rax
    js .fail

    add r15d, ebp
    jmp .strip_loop

.ok:
    xor eax, eax
    jmp .done
.fail:
    mov rax, -1
.done:
    add rsp, 40
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.err_early:
    mov rax, -1
    ret

; ============================================================================
; Internal: x11_handle_selection_clear(rdi=packet_ptr)
; ============================================================================
x11_handle_selection_clear:
    mov eax, [rdi + 12]         ; selection atom
    cmp eax, [rel g_atom_clipboard]
    jne .chk_prim
    mov dword [rel g_x11_own_clip], 0
    ret
.chk_prim:
    cmp eax, [rel g_atom_primary]
    jne .done
    mov dword [rel g_x11_own_primary], 0
.done:
    ret

; ============================================================================
; Internal: x11_serve_selection_request(rdi=packet_ptr)
; Handles a SelectionRequest event and answers with SelectionNotify.
; ============================================================================
x11_serve_selection_request:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 72                 ; locals: [rbp-112..rbp-41]

    mov rbx, rdi                ; request packet
    mov r13d, [rbx + 12]        ; requestor window
    mov r14d, [rbx + 24]        ; requested property atom
    mov r15d, [rbx + 20]        ; requested target atom
    mov eax, [rbx + 16]         ; selection atom
    xor r12d, r12d
    cmp eax, [rel g_atom_clipboard]
    jne .chk_prim
    cmp dword [rel g_x11_own_clip], 0
    je .deny
    jmp .we_own
.chk_prim:
    cmp eax, [rel g_atom_primary]
    jne .deny
    cmp dword [rel g_x11_own_primary], 0
    je .deny
    mov r12d, 1
.we_own:
    test r13d, r13d
    jz .deny
    test r14d, r14d
    jz .deny
    cmp r15d, [rel g_atom_targets]
    je .targets
    cmp r15d, [rel g_atom_utf8]
    je .text
    cmp r15d, 31                ; XA_STRING
    je .text
    cmp r15d, [rel g_atom_text]
    je .text
    cmp r15d, [rel g_atom_tplain]
    je .text
    cmp r15d, [rel g_atom_tplain_u8]
    je .text
    jmp .deny

.targets:
    lea rdi, [rel g_x11_serv_buf]
    mov esi, 48
    call mem_zero
    lea rdi, [rel g_x11_serv_buf]
    mov byte [rdi], 18          ; ChangeProperty
    mov byte [rdi + 1], 0       ; Replace
    mov word [rdi + 2], 12      ; 48 bytes = 12 dwords
    mov [rdi + 4], r13d         ; window = requestor
    mov [rdi + 8], r14d         ; property
    mov dword [rdi + 12], 4     ; XA_ATOM
    mov byte [rdi + 16], 32
    mov byte [rdi + 17], 0
    mov word [rdi + 18], 0
    mov dword [rdi + 20], 6     ; 6 atoms
    mov eax, [rel g_atom_targets]
    mov [rdi + 24], eax
    mov eax, [rel g_atom_utf8]
    mov [rdi + 28], eax
    mov dword [rdi + 32], 31
    mov eax, [rel g_atom_text]
    mov [rdi + 36], eax
    mov eax, [rel g_atom_tplain]
    mov [rdi + 40], eax
    mov eax, [rel g_atom_tplain_u8]
    mov [rdi + 44], eax
    mov edi, [rel g_x11_fd]
    lea rsi, [rel g_x11_serv_buf]
    mov edx, 48
    call sys_write_all
    test rax, rax
    js .deny
    jmp .notify_ok

.text:
    mov edi, r12d
    call clipboard_local_get   ; rax=ptr, edx=len
    mov [rbp - 96], rax
    mov ecx, edx
    test ecx, ecx
    jns .len_ok
    xor ecx, ecx
.len_ok:
    cmp ecx, 16384
    jbe .len_cap
    mov ecx, 16384
.len_cap:
    mov [rbp - 104], ecx
    lea eax, [ecx + 3]
    and eax, ~3
    add eax, 24
    mov [rbp - 112], eax        ; total request bytes
    lea rdi, [rel g_x11_serv_buf]
    mov esi, eax
    call mem_zero
    lea rdi, [rel g_x11_serv_buf]
    mov byte [rdi], 18          ; ChangeProperty
    mov byte [rdi + 1], 0       ; Replace
    mov eax, [rbp - 112]
    shr eax, 2
    mov [rdi + 2], ax
    mov [rdi + 4], r13d         ; window = requestor
    mov [rdi + 8], r14d         ; property
    mov [rdi + 12], r15d        ; type = target atom
    mov byte [rdi + 16], 8      ; format = 8
    mov byte [rdi + 17], 0
    mov word [rdi + 18], 0
    mov eax, [rbp - 104]
    mov [rdi + 20], eax         ; data length in bytes
    lea rdi, [rel g_x11_serv_buf + 24]
    mov rsi, [rbp - 96]
    mov edx, [rbp - 104]
    call mem_copy
    mov edi, [rel g_x11_fd]
    lea rsi, [rel g_x11_serv_buf]
    mov edx, [rbp - 112]
    call sys_write_all
    test rax, rax
    js .deny
    jmp .notify_ok

.deny:
    xor r12d, r12d              ; property = None
    jmp .send_notify
.notify_ok:
    mov r12d, r14d              ; property atom = requested property

.send_notify:
    lea rdi, [rbp - 88]
    mov esi, 44
    call mem_zero
    lea rcx, [rbp - 88]
    mov byte [rcx], 25          ; SendEvent
    mov byte [rcx + 1], 0       ; propagate = False
    mov word [rcx + 2], 11      ; 44 bytes = 11 dwords
    mov dword [rcx + 4], r13d   ; destination = requestor
    mov dword [rcx + 8], 0      ; event_mask = 0
    mov byte [rcx + 12], 31     ; SelectionNotify
    mov byte [rcx + 13], 0
    mov word [rcx + 14], 0
    mov edx, [rbx + 4]          ; time
    mov [rcx + 16], edx
    mov [rcx + 20], r13d        ; requestor
    mov edx, [rbx + 16]         ; selection
    mov [rcx + 24], edx
    mov edx, [rbx + 20]         ; target
    mov [rcx + 28], edx
    mov [rcx + 32], r12d        ; property (or 0)
    mov edi, [rel g_x11_fd]
    lea rsi, [rbp - 88]
    mov edx, 44
    call sys_write_all

    add rsp, 72
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; x11_clipboard_set(edi=which, rsi=ptr, edx=len) -> eax=0
; Takes ownership of CLIPBOARD (which=0) or PRIMARY (which=1).
; ============================================================================
x11_clipboard_set:
    push rbx
    push r12
    sub rsp, 24
    mov ebx, edi
    cmp dword [rel g_x11_fd], 0
    jl .done
    mov r12d, [rel g_atom_clipboard]
    test ebx, ebx
    jz .have_atom
    mov r12d, [rel g_atom_primary]
.have_atom:
    test r12d, r12d
    jz .done
    mov rdi, rsp
    mov esi, 16
    call mem_zero
    mov byte [rsp], 22          ; SetSelectionOwner
    mov byte [rsp + 1], 0
    mov word [rsp + 2], 4       ; 16 bytes = 4 dwords
    mov eax, [rel g_x11_win]
    mov [rsp + 4], eax
    mov [rsp + 8], r12d
    mov dword [rsp + 12], 0     ; time = CurrentTime
    mov edi, [rel g_x11_fd]
    mov rsi, rsp
    mov edx, 16
    call sys_write_all
    test rax, rax
    js .done
    test ebx, ebx
    jnz .own_prim
    mov dword [rel g_x11_own_clip], 1
    jmp .done
.own_prim:
    mov dword [rel g_x11_own_primary], 1
.done:
    xor eax, eax
    add rsp, 24
    pop r12
    pop rbx
    ret

; ============================================================================
; x11_clipboard_get(edi=which, rsi=out, edx=cap) -> eax=len, -1 none/err, -2 self-owned
; Synchronous ConvertSelection with <=200ms timeout (100ms per target attempt).
; ============================================================================
%define XCG_EVBUF       -80     ; 32 bytes
%define XCG_POLLFD      -88     ; 8 bytes
%define XCG_REQ         -120    ; 24 bytes
%define XCG_HDR         -152    ; 32 bytes
%define XCG_SCRATCH     -184    ; 32 bytes
%define XCG_DEADLINE    -192    ; qword
%define XCG_SELATOM     -196    ; dword
%define XCG_TARGET      -200    ; dword
%define XCG_RESLEN      -204    ; dword
%define XCG_READN       -208    ; dword
%define XCG_RET         -212    ; dword

x11_clipboard_get:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 184                ; rsp aligned; locals [rbp-224..rbp-41]

    mov ebx, edi                ; which
    mov r12, rsi                ; out
    mov r13d, edx               ; cap
    cmp dword [rel g_x11_fd], 0
    jl .fail
    test r12, r12
    jz .fail
    test r13d, r13d
    jle .fail
    cmp r13d, 16384
    jbe .cap_ok
    mov r13d, 16384
.cap_ok:
    test ebx, ebx
    jnz .which_prim
    mov eax, [rel g_atom_clipboard]
    mov [rbp + XCG_SELATOM], eax
    cmp dword [rel g_x11_own_clip], 0
    jne .self_owned
    jmp .sel_ok
.which_prim:
    mov eax, [rel g_atom_primary]
    mov [rbp + XCG_SELATOM], eax
    cmp dword [rel g_x11_own_primary], 0
    jne .self_owned
.sel_ok:
    test eax, eax
    jz .fail

    xor r14d, r14d              ; attempt = 0 (UTF8_STRING), 1 (STRING)
.attempt_loop:
    cmp r14d, 2
    jae .fail
    test r14d, r14d
    jnz .use_string
    mov eax, [rel g_atom_utf8]
    test eax, eax
    jnz .target_set
.use_string:
    mov eax, 31                 ; XA_STRING
.target_set:
    mov [rbp + XCG_TARGET], eax

    call sys_now_us
    add rax, 100000             ; 100 ms per attempt
    mov [rbp + XCG_DEADLINE], rax

    lea rdi, [rbp + XCG_REQ]
    mov esi, 24
    call mem_zero
    lea rdi, [rbp + XCG_REQ]
    mov byte [rdi], 24          ; ConvertSelection
    mov byte [rdi + 1], 0
    mov word [rdi + 2], 6       ; 24 bytes = 6 dwords
    mov eax, [rel g_x11_win]
    mov [rdi + 4], eax          ; requestor
    mov eax, [rbp + XCG_SELATOM]
    mov [rdi + 8], eax          ; selection
    mov eax, [rbp + XCG_TARGET]
    mov [rdi + 12], eax         ; target
    mov eax, [rel g_atom_prop]
    mov [rdi + 16], eax         ; property
    mov dword [rdi + 20], 0     ; time = CurrentTime
    mov edi, [rel g_x11_fd]
    lea rsi, [rbp + XCG_REQ]
    mov edx, 24
    call sys_write_all
    test rax, rax
    js .fail

.wait_loop:
    call sys_now_us
    cmp rax, [rbp + XCG_DEADLINE]
    jae .attempt_next
    mov eax, [rel g_x11_fd]
    mov [rbp + XCG_POLLFD], eax
    mov word [rbp + XCG_POLLFD + 4], POLLIN
    mov word [rbp + XCG_POLLFD + 6], 0
    lea rdi, [rbp + XCG_POLLFD]
    mov esi, 1
    mov edx, 10
    call sys_poll
    cmp rax, -EINTR
    je .wait_loop
    test rax, rax
    js .fail
    jz .wait_loop
    movzx eax, word [rbp + XCG_POLLFD + 6]
    test eax, POLLIN
    jz .wait_loop

    mov edi, [rel g_x11_fd]
    lea rsi, [rbp + XCG_EVBUF]
    mov edx, 32
    call sys_read_full
    cmp rax, 32
    jne .fail
    movzx eax, byte [rbp + XCG_EVBUF]
    and eax, 0x7F
    cmp eax, 31                 ; SelectionNotify
    je .got_notify
    cmp eax, 30                 ; SelectionRequest (another client asks us)
    je .serve_req
    cmp eax, 29                 ; SelectionClear
    je .clear_ev
    cmp eax, 1                  ; unexpected reply -> drain
    je .drain_reply
    jmp .wait_loop

.serve_req:
    lea rdi, [rbp + XCG_EVBUF]
    call x11_serve_selection_request
    jmp .wait_loop

.clear_ev:
    lea rdi, [rbp + XCG_EVBUF]
    call x11_handle_selection_clear
    jmp .wait_loop

.drain_reply:
    mov r15d, [rbp + XCG_EVBUF + 4]
    shl r15, 2
.drain_loop:
    test r15, r15
    jz .wait_loop
    mov edx, r15d
    cmp edx, 32
    jbe .dr_sz
    mov edx, 32
.dr_sz:
    mov [rbp + XCG_READN], edx
    mov edi, [rel g_x11_fd]
    lea rsi, [rbp + XCG_SCRATCH]
    call sys_read_full
    test rax, rax
    jle .fail
    sub r15, rax
    jmp .drain_loop

.got_notify:
    mov eax, [rbp + XCG_EVBUF + 20] ; property atom
    test eax, eax
    jz .attempt_next
    cmp eax, [rel g_atom_prop]
    jne .wait_loop
    jmp .read_property

.attempt_next:
    inc r14d
    jmp .attempt_loop

.self_owned:
    mov eax, -2
    jmp .out
.fail:
    mov eax, -1
    jmp .out

.read_property:
    ; GetProperty(delete=1, window, property, AnyPropertyType, offset=0, length=cap/4)
    lea rdi, [rbp + XCG_REQ]
    mov esi, 24
    call mem_zero
    lea rdi, [rbp + XCG_REQ]
    mov byte [rdi], 20          ; GetProperty
    mov byte [rdi + 1], 1       ; delete = True
    mov word [rdi + 2], 6
    mov eax, [rel g_x11_win]
    mov [rdi + 4], eax
    mov eax, [rel g_atom_prop]
    mov [rdi + 8], eax
    mov dword [rdi + 12], 0     ; AnyPropertyType
    mov dword [rdi + 16], 0     ; long_offset
    mov eax, r13d
    shr eax, 2
    test eax, eax
    jnz .ll_ok
    mov eax, 1
.ll_ok:
    mov [rdi + 20], eax
    mov edi, [rel g_x11_fd]
    lea rsi, [rbp + XCG_REQ]
    mov edx, 24
    call sys_write_all
    test rax, rax
    js .fail

    mov edi, [rel g_x11_fd]
    lea rsi, [rbp + XCG_HDR]
    mov edx, 32
    call sys_read_full
    cmp rax, 32
    jne .fail
    cmp byte [rbp + XCG_HDR], 1
    jne .fail

    ; Determine total extra bytes of the property reply
    mov r15d, [rbp + XCG_HDR + 4]
    shl r15, 2                  ; extra_bytes (padded)
    ; Default: invalid/deny
    mov dword [rbp + XCG_RET], -1
    mov dword [rbp + XCG_RESLEN], 0
    mov dword [rbp + XCG_READN], 0

    ; Validate property type is a text type
    mov eax, [rbp + XCG_HDR + 8] ; actual type atom
    test eax, eax
    jz .drain_extra
    cmp eax, [rel g_atom_utf8]
    je .type_ok
    cmp eax, 31
    je .type_ok
    cmp eax, [rel g_atom_text]
    je .type_ok
    cmp eax, [rel g_atom_tplain]
    je .type_ok
    cmp eax, [rel g_atom_tplain_u8]
    je .type_ok
    jmp .drain_extra
.type_ok:
    movzx eax, byte [rbp + XCG_HDR + 1] ; format
    mov ecx, [rbp + XCG_HDR + 16]       ; value_len in format units
    cmp eax, 8
    je .fmt_ok
    cmp eax, 32
    jne .drain_extra
    shl ecx, 2
.fmt_ok:
    test ecx, ecx
    jle .drain_extra
    cmp ecx, r13d
    jbe .c1
    mov ecx, r13d
.c1:
    cmp ecx, r15d
    jbe .c2
    mov ecx, r15d
.c2:
    mov [rbp + XCG_RESLEN], ecx
    mov [rbp + XCG_RET], ecx

    ; Read min(extra, cap) bytes directly into caller buffer
    mov eax, r15d
    cmp eax, r13d
    jbe .rn_ok
    mov eax, r13d
.rn_ok:
    mov [rbp + XCG_READN], eax
    test eax, eax
    jz .no_read
    mov edi, [rel g_x11_fd]
    mov rsi, r12
    mov edx, eax
    call sys_read_full
    mov ecx, [rbp + XCG_READN]
    cmp rax, rcx
    jne .fail
.no_read:
.drain_extra:
    mov r14d, r15d
    sub r14d, [rbp + XCG_READN]
.extra_loop:
    test r14d, r14d
    jle .ret_from_prop
    mov edx, r14d
    cmp edx, 32
    jbe .ex_sz
    mov edx, 32
.ex_sz:
    mov [rbp + XCG_SCRATCH + 0], edx
    mov edi, [rel g_x11_fd]
    lea rsi, [rbp + XCG_SCRATCH]
    call sys_read_full
    test rax, rax
    jle .fail
    sub r14d, eax
    jmp .extra_loop
.ret_from_prop:
    mov eax, [rbp + XCG_RET]
    jmp .out

.out:
    add rsp, 184
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; x11_poll_event(rdi=x11_ptr, rsi=extra_fd, rdx=timeout_ms, rcx=out_ev_ptr) -> rax
; Returns: 1 = X11 event in out_ev_ptr, 2 = extra_fd readable, 0 = timeout, -1 = err/close
; ============================================================================
x11_poll_event:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 88                 ; [rsp..rsp+15]=pollfd[2], [rsp+16..rsp+47]=evbuf[32], [rsp+48..]=scratch

    mov rbx, rdi                ; x11_ptr
    mov r12d, esi               ; extra_fd
    mov r13d, edx               ; timeout_ms
    mov r14, rcx                ; out_ev_ptr

.poll_again:
    ; Setup pollfd[0] = X11_FD
    mov eax, [rbx + X11_FD]
    test eax, eax
    js .err
    mov [rsp], eax
    mov word [rsp + 4], POLLIN
    mov word [rsp + 6], 0
    mov esi, 1                  ; nfds = 1
    test r12d, r12d
    js .do_poll
    mov [rsp + 8], r12d
    mov word [rsp + 12], POLLIN
    mov word [rsp + 14], 0
    mov esi, 2
.do_poll:
    mov rdi, rsp
    mov edx, r13d
    call sys_poll
    cmp rax, -EINTR
    je .poll_again
    test rax, rax
    js .err
    jz .timeout

    ; Check X11_FD revents
    movzx eax, word [rsp + 6]
    test eax, POLLIN
    jnz .read_x11
    test eax, (POLLERR | POLLHUP)
    jnz .err

    ; Check extra_fd revents
    test r12d, r12d
    js .timeout
    movzx eax, word [rsp + 14]
    test eax, (POLLIN | POLLERR | POLLHUP)
    jnz .extra_ready
    jmp .timeout

.read_x11:
    mov edi, [rbx + X11_FD]
    lea rsi, [rsp + 16]
    mov edx, 32
    call sys_read_full
    cmp rax, 32
    jne .err

    ; If unexpected reply packet (type==1), drain any extra words
    movzx eax, byte [rsp + 16]
    cmp eax, 1
    jne .dispatch_ev
    mov r15d, [rsp + 16 + 4]    ; extra dwords
    shl r15, 2
.drain_rep:
    test r15, r15
    jz .drain_done
    mov rdx, r15
    cmp rdx, 32
    jbe .dr_sz
    mov rdx, 32
.dr_sz:
    mov edi, [rbx + X11_FD]
    lea rsi, [rsp + 48]
    call sys_read_full
    test rax, rax
    jle .err
    sub r15, rax
    jmp .drain_rep
.drain_done:
    xor r13d, r13d              ; subsequent poll is non-blocking
    jmp .poll_again

.dispatch_ev:
    ; Zero out_ev_ptr
    mov rdi, r14
    mov esi, EV_SIZE
    call mem_zero

    movzx eax, byte [rsp + 16]
    and eax, 0x7F               ; mask SendEvent bit

    cmp eax, 12                 ; Expose
    je .ev_expose
    cmp eax, 22                 ; ConfigureNotify
    je .ev_configure
    cmp eax, 4                  ; ButtonPress
    je .ev_button
    cmp eax, 5                  ; ButtonRelease
    je .ev_button_release
    cmp eax, 6                  ; MotionNotify
    je .ev_motion
    cmp eax, 2                  ; KeyPress
    je .ev_keypress
    cmp eax, 33                 ; ClientMessage
    je .ev_client_msg
    cmp eax, 30                 ; SelectionRequest
    je .ev_sel_request
    cmp eax, 29                 ; SelectionClear
    je .ev_sel_clear
    cmp eax, 31                 ; SelectionNotify (async stray)
    je .ev_ignore

    ; Ignored X11 event: poll again with timeout=0 to check queued events
    xor r13d, r13d
    jmp .poll_again

.ev_expose:
    mov dword [r14 + EV_TYPE], EV_EXPOSE
    mov eax, 1
    jmp .done

.ev_configure:
    movzx eax, word [rsp + 16 + 20] ; width
    movzx ecx, word [rsp + 16 + 22] ; height
    test eax, eax
    jz .ev_ignore
    test ecx, ecx
    jz .ev_ignore
    cmp eax, [rbx + X11_WIDTH]
    jne .do_resize
    cmp ecx, [rbx + X11_HEIGHT]
    je .ev_ignore
.do_resize:
    mov [rbx + X11_WIDTH], eax
    mov [rbx + X11_HEIGHT], ecx
    mov dword [r14 + EV_TYPE], EV_RESIZE
    mov [r14 + EV_W], eax
    mov [r14 + EV_H], ecx
    mov eax, 1
    jmp .done

.ev_button:
    mov dword [r14 + EV_TYPE], EV_MOUSE_DOWN
    movzx eax, byte [rsp + 16 + 1]  ; button
    mov [r14 + EV_BUTTON], eax
    movsx eax, word [rsp + 16 + 24] ; event_x
    mov [r14 + EV_X], eax
    movsx eax, word [rsp + 16 + 26] ; event_y
    mov [r14 + EV_Y], eax
    mov eax, 1
    jmp .done

.ev_button_release:
    mov dword [r14 + EV_TYPE], EV_MOUSE_UP
    movzx eax, byte [rsp + 16 + 1]  ; button
    mov [r14 + EV_BUTTON], eax
    movsx eax, word [rsp + 16 + 24] ; event_x
    mov [r14 + EV_X], eax
    movsx eax, word [rsp + 16 + 26] ; event_y
    mov [r14 + EV_Y], eax
    mov eax, 1
    jmp .done

.ev_sel_request:
    lea rdi, [rsp + 16]
    call x11_serve_selection_request
    xor r13d, r13d
    jmp .poll_again

.ev_sel_clear:
    lea rdi, [rsp + 16]
    call x11_handle_selection_clear
    xor r13d, r13d
    jmp .poll_again

.ev_motion:
    mov dword [r14 + EV_TYPE], EV_MOUSE_MOVE
    movsx eax, word [rsp + 16 + 24]
    mov [r14 + EV_X], eax
    movsx eax, word [rsp + 16 + 26]
    mov [r14 + EV_Y], eax
    mov eax, 1
    jmp .done

.ev_client_msg:
    mov eax, [rsp + 16 + 12]        ; data32[0]
    cmp eax, [rbx + X11_WM_DELETE_WIN]
    jne .ev_ignore
    mov dword [r14 + EV_TYPE], EV_CLOSE
    mov eax, 1
    jmp .done

.ev_keypress:
    movzx ecx, byte [rsp + 16 + 1]  ; keycode
    movzx edx, word [rsp + 16 + 28] ; X11 modifier state
    ; Normalize mods: Shift(1)->MOD_SHIFT(1), Control(4)->MOD_CTRL(2), Mod1(8)->MOD_ALT(4)
    xor r8d, r8d
    test edx, 1
    jz .m_ctrl
    or r8d, MOD_SHIFT
.m_ctrl:
    test edx, 4
    jz .m_alt
    or r8d, MOD_CTRL
.m_alt:
    test edx, 8
    jz .m_done
    or r8d, MOD_ALT
.m_done:
    ; Look up keysym in X11_KEYMAP_PTR
    mov r9, [rbx + X11_KEYMAP_PTR]
    test r9, r9
    jz .ev_ignore
    cmp ecx, [rbx + X11_MIN_KEYCODE]
    jb .ev_ignore
    cmp ecx, [rbx + X11_MAX_KEYCODE]
    ja .ev_ignore
    sub ecx, [rbx + X11_MIN_KEYCODE]
    mov r10d, [rbx + X11_KEYSYMS_PER_CODE]
    test r10d, r10d
    jz .ev_ignore
    imul rcx, r10               ; base index in keysym array

    ; Choose column: 1 if Shift and keysyms_per_code > 1, else 0
    xor r11d, r11d
    test r8d, MOD_SHIFT
    jz .ks_fetch
    cmp r10d, 1
    jbe .ks_fetch
    mov r11d, 1
.ks_fetch:
    lea rax, [rcx + r11]
    mov eax, [r9 + rax * 4]     ; keysym
    test eax, eax
    jnz .ks_caps
    ; Fallback to column 0 if shifted column is NoSymbol (0)
    mov eax, [r9 + rcx * 4]
    test eax, eax
    jz .ev_ignore
    ; If Shift pressed and lowercase a..z, uppercase it
    test r8d, MOD_SHIFT
    jz .ks_caps
    cmp eax, 'a'
    jb .ks_caps
    cmp eax, 'z'
    ja .ks_caps
    sub eax, 32
.ks_caps:
    ; Handle CapsLock (bit 1 of X11 state) for a..z / A..Z
    test edx, 2
    jz .ks_map
    cmp eax, 'a'
    jb .caps_up
    cmp eax, 'z'
    ja .ks_map
    sub eax, 32
    jmp .ks_map
.caps_up:
    cmp eax, 'A'
    jb .ks_map
    cmp eax, 'Z'
    ja .ks_map
    add eax, 32

.ks_map:
    ; Printable ASCII 0x20..0x7E
    cmp eax, 0x20
    jb .ks_special
    cmp eax, 0x7E
    jbe .ks_emit

.ks_special:
    cmp eax, 0xFF08
    je .k_bs
    cmp eax, 0xFF0D
    je .k_enter
    cmp eax, 0xFF8D             ; KP_Enter
    je .k_enter
    cmp eax, 0xFF1B
    je .k_esc
    cmp eax, 0xFF09
    je .k_tab
    cmp eax, 0xFF52
    je .k_up
    cmp eax, 0xFF54
    je .k_down
    cmp eax, 0xFF51
    je .k_left
    cmp eax, 0xFF53
    je .k_right
    cmp eax, 0xFF55
    je .k_pgup
    cmp eax, 0xFF56
    je .k_pgdn
    cmp eax, 0xFF50
    je .k_home
    cmp eax, 0xFF57
    je .k_end
    cmp eax, 0xFFFF
    je .k_del
    cmp eax, 0xFF63
    je .k_insert
    cmp eax, 0xFFC9
    je .k_f12
    jmp .ev_ignore

.k_bs:    mov eax, UIKEY_BACKSPACE
          jmp .ks_emit
.k_enter: mov eax, UIKEY_ENTER
          jmp .ks_emit
.k_esc:   mov eax, UIKEY_ESCAPE
          jmp .ks_emit
.k_tab:   mov eax, UIKEY_TAB
          jmp .ks_emit
.k_up:    mov eax, UIKEY_UP
          jmp .ks_emit
.k_down:  mov eax, UIKEY_DOWN
          jmp .ks_emit
.k_left:  mov eax, UIKEY_LEFT
          jmp .ks_emit
.k_right: mov eax, UIKEY_RIGHT
          jmp .ks_emit
.k_pgup:  mov eax, UIKEY_PGUP
          jmp .ks_emit
.k_pgdn:  mov eax, UIKEY_PGDN
          jmp .ks_emit
.k_home:  mov eax, UIKEY_HOME
          jmp .ks_emit
.k_end:   mov eax, UIKEY_END
          jmp .ks_emit
.k_del:   mov eax, UIKEY_DELETE
          jmp .ks_emit
.k_insert: mov eax, UIKEY_INSERT
          jmp .ks_emit
.k_f12:   mov eax, UIKEY_F12

.ks_emit:
    mov dword [r14 + EV_TYPE], EV_KEYPRESS
    mov [r14 + EV_KEY], eax
    mov [r14 + EV_MODS], r8d
    mov eax, 1
    jmp .done

.ev_ignore:
    xor r13d, r13d
    jmp .poll_again

.extra_ready:
    mov eax, 2
    jmp .done
.timeout:
    xor eax, eax
    jmp .done
.err:
    mov rax, -1
.done:
    add rsp, 88
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; x11_close(rdi=x11_ptr)
; ============================================================================
x11_close:
    push rbx
    mov rbx, rdi
    mov eax, [rbx + X11_FD]
    test eax, eax
    js .free_km
    mov edi, eax
    call sys_close
    mov dword [rbx + X11_FD], -1
.free_km:
    mov rdi, [rbx + X11_KEYMAP_PTR]
    test rdi, rdi
    jz .done
    mov rsi, [rbx + X11_KEYMAP_SIZE]
    call mem_free_pages
    mov qword [rbx + X11_KEYMAP_PTR], 0
    mov qword [rbx + X11_KEYMAP_SIZE], 0
.done:
    pop rbx
    ret
