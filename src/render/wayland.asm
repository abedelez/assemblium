; src/render/wayland.asm - Native Raw Wayland Wire Protocol Client (Zero libwayland-client)
; 100% Pure x86-64 NASM Assembly. Zero C, zero libc, zero external libraries.
;
; Speaks Wayland binary wire protocol directly over AF_UNIX SOCK_STREAM socket at
; $XDG_RUNTIME_DIR/$WAYLAND_DISPLAY (fallback wayland-0):
;   - wl_display (id 1): sync (op 0), get_registry (op 1)
;   - wl_registry (id 2): global events (op 0), bind (op 0)
;   - wl_compositor (id 3): create_surface (op 0 -> id 7)
;   - wl_shm (id 4): create_pool (op 0 -> id 11 with SCM_RIGHTS memfd)
;   - wl_shm_pool (id 11): create_buffer (op 0 -> id 12 ARGB8888), destroy (op 1)
;   - wl_buffer (id 12): destroy (op 0)
;   - wl_surface (id 7): attach (op 1), damage (op 2), commit (op 6), destroy (op 0)
;   - xdg_wm_base (id 5): get_xdg_surface (op 2 -> id 8), pong (op 3)
;   - xdg_surface (id 8): get_toplevel (op 1 -> id 9), ack_configure (op 4)
;   - xdg_toplevel (id 9): set_title (op 2), configure/close events
;   - wl_seat (id 6): get_pointer (op 0 -> id 13), get_keyboard (op 1 -> id 14)
;
; Exports:
;   wl_is_available(rdi=envp) -> eax (1 if available, 0 otherwise)
;   wl_connect(rdi=wl_state_ptr, esi=width, edx=height, rcx=envp) -> rax=0 ok, -1 err
;   wl_set_title(rdi=wl_state_ptr, rsi=title_ptr, rdx=title_len)
;   wl_present(rdi=wl_state_ptr, rsi=fb_ptr) -> rax=0 ok, -1 err
;   wl_poll_event(rdi=wl_state_ptr, esi=extra_fd, edx=timeout_ms, rcx=ev_out) -> rax
;   wl_close(rdi=wl_state_ptr)

%include "syscall.inc"
%include "abi.inc"

extern sys_socket, sys_connect, sys_close, sys_poll, sys_stat
extern sys_sendmsg, sys_recvmsg, sys_mmap, sys_munmap
extern sys_write_all, sys_read_full, sys_lseek, sys_nanosleep, sys_now_us
extern ipc_create_memfd
extern mem_alloc_pages, mem_free_pages, mem_copy, mem_zero
extern str_len, str_ncmp
extern clipboard_local_get

; ============================================================================
; WlState Struct (96 bytes exact — fits cleanly inside X11_SIZE / BS_X11)
; ============================================================================
%define WL_FD               0       ; dword: Unix domain socket fd (-1 if closed)
%define WL_WIDTH            4       ; dword: surface width
%define WL_HEIGHT           8       ; dword: surface height
%define WL_MEMFD            12      ; dword: memfd for wl_shm_pool (-1 if closed)
%define WL_SHM_PTR          16      ; qword: mmap'd MAP_SHARED ARGB8888 buffer
%define WL_SHM_SIZE         24      ; qword: mmap byte length
%define WL_GLOBALS_MASK     32      ; dword: bitmask of bound globals/devices
%define WL_SYNC_DONE        36      ; dword: 1 when initial wl_display.sync completed
%define WL_CONFIGURED       40      ; dword: 1 after first xdg_surface.configure
%define WL_PTR_X            44      ; dword: cached pointer x
%define WL_PTR_Y            48      ; dword: cached pointer y
%define WL_MODS             52      ; dword: normalized MOD_SHIFT | MOD_CTRL | MOD_ALT
%define WL_PENDING_W        56      ; dword: pending xdg_toplevel configure width
%define WL_PENDING_H        60      ; dword: pending xdg_toplevel configure height
%define WL_RX_BUF           64      ; qword: 4096-byte receive buffer
%define WL_RX_OFF           72      ; dword: current parse offset in WL_RX_BUF
%define WL_RX_LEN           76      ; dword: valid bytes in WL_RX_BUF
%define WL_FLAGS            80      ; dword: bit0=pending_initial_expose
%define WL_SIZE             96

; WL_GLOBALS_MASK bits
%define WLG_COMPOSITOR      0x01
%define WLG_SHM             0x02
%define WLG_XDG_WM_BASE     0x04
%define WLG_SEAT            0x08
%define WLG_POINTER         0x10
%define WLG_KEYBOARD        0x20
%define WLG_DATA_DEVICE_MGR 0x40

; Fixed Wayland Client Object IDs
%define WL_ID_DISPLAY       1
%define WL_ID_REGISTRY      2
%define WL_ID_COMPOSITOR    3
%define WL_ID_SHM           4
%define WL_ID_XDG_WM_BASE   5
%define WL_ID_SEAT          6
%define WL_ID_SURFACE       7
%define WL_ID_XDG_SURFACE   8
%define WL_ID_XDG_TOPLEVEL  9
%define WL_ID_SYNC_CB       10
%define WL_ID_SHM_POOL      11
%define WL_ID_BUFFER        12
%define WL_ID_POINTER       13
%define WL_ID_KEYBOARD      14
%define WL_ID_DATA_MGR      15
%define WL_ID_DATA_DEVICE   16

%define WL_RX_CAP           4096
%define MSG_NOSIGNAL        0x4000
%define CMSG_LEN_FD         20
%define CMSG_SPACE_FD       24

; Linux evdev button codes
%define BTN_LEFT            0x110
%define BTN_RIGHT           0x111
%define BTN_MIDDLE          0x112

section .rodata

env_wl_display:     db "WAYLAND_DISPLAY=", 0
env_xdg_runtime:    db "XDG_RUNTIME_DIR=", 0
default_wl_disp:    db "wayland-0", 0
wl_memfd_name:      db "assemblium-wl-shm", 0
wl_default_title:   db "Assemblium"

iface_compositor:   db "wl_compositor", 0
iface_shm:          db "wl_shm", 0
iface_xdg_wm_base:  db "xdg_wm_base", 0
iface_seat:         db "wl_seat", 0
iface_data_mgr:     db "wl_data_device_manager", 0
mime_utf8:          db "text/plain;charset=utf-8", 0
mime_plain:         db "text/plain", 0
mime_utf8_string:   db "UTF8_STRING", 0

; Linux evdev keycode -> lowercase ASCII (keycodes 0..57)
evdev_lower:
    db 0,   0,  '1', '2', '3', '4', '5', '6', '7', '8', '9', '0', '-', '=', 0,   0
    db 'q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p', '[', ']', 0,   0,   'a', 's'
    db 'd', 'f', 'g', 'h', 'j', 'k', 'l', ';', 39,  '`', 0,   '\', 'z', 'x', 'c', 'v'
    db 'b', 'n', 'm', ',', '.', '/', 0,   '*', 0,   ' '

; Linux evdev keycode -> shifted ASCII (keycodes 0..57)
evdev_upper:
    db 0,   0,  '!', '@', '#', '$', '%', '^', '&', '*', '(', ')', '_', '+', 0,   0
    db 'Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P', '{', '}', 0,   0,   'A', 'S'
    db 'D', 'F', 'G', 'H', 'J', 'K', 'L', ':', '"', '~', 0,   '|', 'Z', 'X', 'C', 'V'
    db 'B', 'N', 'M', '<', '>', '?', 0,   '*', 0,   ' '

section .bss
align 4
g_wl_fd:            resd 1
g_wl_serial:        resd 1
g_wl_owns:          resd 1
g_wl_offer_id:      resd 1
g_wl_offer_mask:    resd 1
g_wl_src_id:        resd 1
g_wl_next_id:       resd 1
g_wl_rx_fd:         resd 1
g_wl_data_ready:    resd 1

section .text

global wl_is_available, wl_connect, wl_set_title, wl_present, wl_poll_event, wl_close
global wl_clipboard_set, wl_clipboard_get

; ============================================================================
; Internal helper: wl_find_env(rdi=envp, rsi=key_cstr, rdx=key_len) -> rax = val_ptr or 0
; ============================================================================
wl_find_env:
    test rdi, rdi
    jz .not_found
    push rbx
    push r12
    push r13
    mov rbx, rdi                ; envp
    mov r12, rsi                ; key
    mov r13, rdx                ; key_len
.loop:
    mov rdi, [rbx]
    test rdi, rdi
    jz .none
    mov rsi, r12
    mov rdx, r13
    call str_ncmp
    test rax, rax
    jz .found
    add rbx, 8
    jmp .loop
.found:
    mov rax, [rbx]
    add rax, r13
    pop r13
    pop r12
    pop rbx
    ret
.none:
    pop r13
    pop r12
    pop rbx
.not_found:
    xor eax, eax
    ret

; ============================================================================
; Internal helper: wl_build_sock_path(rdi=envp, rsi=out_buf_108, edx=require_disp_env)
;   -> rax = path_len (>0) or 0 on error
; Builds $XDG_RUNTIME_DIR/$WAYLAND_DISPLAY (or absolute $WAYLAND_DISPLAY).
; ============================================================================
wl_build_sock_path:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov rbx, rdi                ; envp
    mov r12, rsi                ; out_buf
    mov r15d, edx               ; require_disp_env

    ; Find WAYLAND_DISPLAY=
    mov rdi, rbx
    lea rsi, [rel env_wl_display]
    mov edx, 16
    call wl_find_env
    mov r13, rax                ; disp_val (or 0)

    ; Find XDG_RUNTIME_DIR=
    mov rdi, rbx
    lea rsi, [rel env_xdg_runtime]
    mov edx, 16
    call wl_find_env
    mov r14, rax                ; xdg_val (or 0)

    ; Check requirements
    test r15d, r15d
    jz .allow_fallback
    test r13, r13
    jz .fail
    cmp byte [r13], 0
    je .fail
    test r14, r14
    jz .fail
    cmp byte [r14], 0
    je .fail
    jmp .build

.allow_fallback:
    test r13, r13
    jz .use_default_disp
    cmp byte [r13], 0
    jne .build
.use_default_disp:
    lea r13, [rel default_wl_disp]

.build:
    ; If WAYLAND_DISPLAY starts with '/', copy it directly
    cmp byte [r13], '/'
    jne .join_dir
    mov rdi, r13
    call str_len
    test rax, rax
    jz .fail
    cmp rax, 107
    ja .fail
    mov rbx, rax
    mov rdi, r12
    mov rsi, r13
    mov rdx, rbx
    call mem_copy
    mov byte [r12 + rbx], 0
    mov rax, rbx
    jmp .done

.join_dir:
    test r14, r14
    jz .fail
    mov rdi, r14
    call str_len
    test rax, rax
    jz .fail
    mov rbx, rax                ; xdg_len
    mov rdi, r13
    call str_len
    test rax, rax
    jz .fail
    mov r15, rax                ; disp_len
    lea rax, [rbx + r15 + 1]    ; xdg_len + '/' + disp_len
    cmp rax, 107
    ja .fail

    mov rdi, r12
    mov rsi, r14
    mov rdx, rbx
    call mem_copy
    mov byte [r12 + rbx], '/'
    lea rdi, [r12 + rbx + 1]
    mov rsi, r13
    mov rdx, r15
    call mem_copy
    lea rax, [rbx + r15 + 1]
    mov byte [r12 + rax], 0
    jmp .done

.fail:
    xor eax, eax
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal helper: wl_send_raw(edi=fd, rsi=buf, edx=len, ecx=pass_fd_or_neg1) -> rax=0 ok, <0 err
; Sends a Wayland wire message over SOCK_STREAM with optional SCM_RIGHTS fd.
; ============================================================================
wl_send_raw:
    test ecx, ecx
    jns .send_with_fd
    ; Plain stream send via sendmsg(MSG_NOSIGNAL)
.plain_send:
    push rbx
    sub rsp, 112                ; [rsp+0..15]=iov, [rsp+16..71]=msghdr
    mov ebx, edi
    mov [rsp + 0], rsi
    mov eax, edx
    mov [rsp + 8], rax
    xor eax, eax
    mov [rsp + 16], rax         ; msg_name
    mov [rsp + 24], rax         ; msg_namelen
    lea r8, [rsp + 0]
    mov [rsp + 32], r8          ; msg_iov
    mov qword [rsp + 40], 1     ; msg_iovlen
    mov [rsp + 48], rax         ; msg_control
    mov [rsp + 56], rax         ; msg_controllen
    mov [rsp + 64], rax         ; msg_flags
.plain_retry:
    mov edi, ebx
    lea rsi, [rsp + 16]
    mov edx, MSG_NOSIGNAL
    call sys_sendmsg
    cmp rax, -EINTR
    je .plain_retry
    test rax, rax
    jle .plain_err
    ; Advance if partial write
    sub [rsp + 8], rax
    add [rsp + 0], rax
    cmp qword [rsp + 8], 0
    ja .plain_retry
    xor eax, eax
    add rsp, 112
    pop rbx
    ret
.plain_err:
    mov rax, -1
    add rsp, 112
    pop rbx
    ret

.send_with_fd:
    push rbx
    sub rsp, 128                ; [rsp+0..15]=iov, [rsp+16..71]=msghdr, [rsp+72..95]=cmsg
    mov ebx, edi
    mov [rsp + 0], rsi
    mov eax, edx
    mov [rsp + 8], rax

    xor eax, eax
    mov [rsp + 16], rax         ; msg_name
    mov [rsp + 24], rax         ; msg_namelen
    lea r8, [rsp + 0]
    mov [rsp + 32], r8          ; msg_iov
    mov qword [rsp + 40], 1     ; msg_iovlen
    lea r8, [rsp + 72]
    mov [rsp + 48], r8          ; msg_control
    mov qword [rsp + 56], CMSG_SPACE_FD
    mov [rsp + 64], rax         ; msg_flags

    mov qword [rsp + 72], CMSG_LEN_FD
    mov dword [rsp + 80], SOL_SOCKET
    mov dword [rsp + 84], SCM_RIGHTS
    mov [rsp + 88], ecx         ; fd
    mov dword [rsp + 92], 0

.fd_retry:
    mov edi, ebx
    lea rsi, [rsp + 16]
    mov edx, MSG_NOSIGNAL
    call sys_sendmsg
    cmp rax, -EINTR
    je .fd_retry
    test rax, rax
    jle .fd_err
    xor eax, eax
    add rsp, 128
    pop rbx
    ret
.fd_err:
    mov rax, -1
    add rsp, 128
    pop rbx
    ret

; ============================================================================
; Internal helper: wl_send_bind(rdi=wl, esi=name, rdx=iface_cstr, ecx=ver, r8d=new_id)
; Sends wl_registry(2).bind(name, iface, ver, new_id) [opcode 0].
; ============================================================================
wl_send_bind:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 128                ; message buffer (up to 112 bytes)

    mov rbx, rdi                ; wl
    mov r12d, esi               ; name
    mov r13, rdx                ; iface_cstr
    mov r14d, ecx               ; version
    mov r15d, r8d               ; new_id

    mov rdi, r13
    call str_len
    inc rax                     ; len_with_nul
    cmp rax, 64
    ja .done
    mov rcx, rax                ; rcx = len_with_nul
    lea rdx, [rax + 3]
    and rdx, ~3                 ; rdx = padded_len

    ; Total size = 8 (hdr) + 4 (name) + 4 (str_len) + padded_len + 4 (ver) + 4 (new_id)
    lea r8, [rdx + 24]

    ; Zero buffer
    push rcx
    push rdx
    push r8
    mov rdi, rsp
    add rdi, 24
    mov rsi, r8
    call mem_zero
    pop r8
    pop rdx
    pop rcx

    ; Header
    mov dword [rsp + 0], WL_ID_REGISTRY
    mov eax, r8d
    shl eax, 16                 ; opcode 0 (bind)
    mov [rsp + 4], eax
    mov [rsp + 8], r12d         ; global name
    mov [rsp + 12], ecx         ; interface string len (with NUL)

    ; Copy interface string including NUL
    push rdx
    push r8
    lea rdi, [rsp + 16 + 16]    ; rsp + 16
    mov rsi, r13
    mov rdx, rcx
    call mem_copy
    pop r8
    pop rdx

    ; version and new_id at offset 16 + padded_len
    mov [rsp + 16 + rdx], r14d
    mov [rsp + 20 + rdx], r15d

    mov edi, [rbx + WL_FD]
    mov rsi, rsp
    mov edx, r8d
    mov ecx, -1
    call wl_send_raw

.done:
    add rsp, 128
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal helper: wl_recv_more(rdi=wl) -> rax = bytes read (>0), 0 EOF, <0 err
; Compacts WL_RX_BUF and reads incoming Wayland wire bytes via recvmsg,
; closing any ancillary SCM_RIGHTS FDs (e.g. wl_keyboard.keymap) to avoid leaks.
; ============================================================================
wl_recv_more:
    push rbx
    push r12
    sub rsp, 120                ; [rsp+0..15]=iov, [rsp+16..71]=msghdr, [rsp+72..95]=cmsg

    mov rbx, rdi
    mov r12, [rbx + WL_RX_BUF]
    test r12, r12
    jz .err

    ; Compact unread bytes to offset 0 if WL_RX_OFF > 0
    mov eax, [rbx + WL_RX_OFF]
    test eax, eax
    jz .no_compact
    mov ecx, [rbx + WL_RX_LEN]
    sub ecx, eax
    mov dword [rbx + WL_RX_OFF], 0
    mov [rbx + WL_RX_LEN], ecx
    test ecx, ecx
    jz .no_compact
    mov rdi, r12
    lea rsi, [r12 + rax]
    mov edx, ecx
    call mem_copy
.no_compact:
    mov eax, [rbx + WL_RX_LEN]
    mov ecx, WL_RX_CAP
    sub ecx, eax
    test ecx, ecx
    jle .err

    lea rdx, [r12 + rax]
    mov [rsp + 0], rdx          ; iov_base
    mov [rsp + 8], rcx          ; iov_len

    xor eax, eax
    mov [rsp + 16], rax
    mov [rsp + 24], rax
    lea rdx, [rsp + 0]
    mov [rsp + 32], rdx
    mov qword [rsp + 40], 1
    lea rdx, [rsp + 72]
    mov [rsp + 48], rdx
    mov qword [rsp + 56], CMSG_SPACE_FD
    mov [rsp + 64], rax
    mov [rsp + 72], rax
    mov [rsp + 80], rax
    mov [rsp + 88], rax

.retry:
    mov edi, [rbx + WL_FD]
    lea rsi, [rsp + 16]
    xor edx, edx
    call sys_recvmsg
    cmp rax, -EINTR
    je .retry
    test rax, rax
    jle .done

    add [rbx + WL_RX_LEN], eax

    ; Stash any received SCM_RIGHTS fd (keymap fd or clipboard source fd).
    mov rcx, [rsp + 56]
    cmp rcx, CMSG_LEN_FD
    jb .done
    cmp dword [rsp + 80], SOL_SOCKET
    jne .done
    cmp dword [rsp + 84], SCM_RIGHTS
    jne .done
    mov edi, [rsp + 88]
    test edi, edi
    js .done
    push rax
    push rdi
    mov edi, [rel g_wl_rx_fd]
    test edi, edi
    js .no_prev_fd
    call sys_close
.no_prev_fd:
    pop rdi
    pop rax
    mov [rel g_wl_rx_fd], edi
    jmp .done

.err:
    mov rax, -1
.done:
    add rsp, 120
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal helper: wl_dispatch_one(rdi=wl, rsi=ev_out_or_null)
;   -> eax = 1 if UI event written to ev_out, 0 if protocol event handled, -1 if need more bytes
; Consumes one complete Wayland message from WL_RX_BUF if available.
; ============================================================================
wl_dispatch_one:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48                 ; scratch for small reply messages (pong, ack_configure, get_ptr/kbd)

    mov rbx, rdi                ; wl
    mov r12, rsi                ; ev_out (may be NULL)

    mov eax, [rbx + WL_RX_LEN]
    mov ecx, [rbx + WL_RX_OFF]
    sub eax, ecx                ; avail bytes
    cmp eax, 8
    jb .need_more

    mov r13, [rbx + WL_RX_BUF]
    add r13, rcx                ; msg_ptr

    mov r14d, [r13 + 0]         ; obj_id
    mov r15d, [r13 + 4]         ; (size << 16) | opcode
    mov edx, r15d
    shr edx, 16                 ; msg_size
    cmp edx, 8
    jb .bad_msg
    cmp eax, edx
    jb .need_more

    ; Advance rx offset past this message
    add ecx, edx
    mov [rbx + WL_RX_OFF], ecx
    cmp ecx, [rbx + WL_RX_LEN]
    jne .do_dispatch
    mov dword [rbx + WL_RX_OFF], 0
    mov dword [rbx + WL_RX_LEN], 0

.do_dispatch:
    and r15d, 0xFFFF            ; opcode

    ; --- Dynamic data source / offer objects ---
    mov eax, [rel g_wl_src_id]
    test eax, eax
    jz .chk_dyn_offer
    cmp r14d, eax
    je .handle_data_source
.chk_dyn_offer:
    mov eax, [rel g_wl_offer_id]
    test eax, eax
    jz .chk_data_objs
    cmp r14d, eax
    je .handle_data_offer
.chk_data_objs:
    cmp r14d, WL_ID_DATA_MGR
    je .handled
    cmp r14d, WL_ID_DATA_DEVICE
    je .chk_data_device

    ; --- wl_registry (id=2), op 0 = global(name, iface, version) ---
    cmp r14d, WL_ID_REGISTRY
    jne .chk_sync_cb
    cmp r15d, 0
    jne .handled
    cmp edx, 20
    jb .handled
    mov eax, [r13 + 8]          ; global name
    mov ecx, [r13 + 12]         ; str_len (includes NUL)
    test ecx, ecx
    jz .handled
    lea r8d, [ecx + 3]
    and r8d, ~3                 ; padded str len
    lea r9d, [r8d + 20]
    cmp r9d, edx
    ja .handled
    mov r10d, [r13 + 16 + r8]   ; version
    lea r11, [r13 + 16]         ; iface_str

    ; Check "wl_compositor" (len 14 incl NUL)
    cmp dword [r13 + 12], 14
    jne .chk_g_shm
    push r10
    push r11
    mov rdi, r11
    lea rsi, [rel iface_compositor]
    mov edx, 14
    call str_ncmp
    pop r11
    pop r10
    test rax, rax
    jnz .chk_g_shm
    ; Bind wl_compositor (id 3, ver min(ver, 4))
    mov ecx, r10d
    cmp ecx, 4
    jbe .vc_ok
    mov ecx, 4
.vc_ok:
    mov rdi, rbx
    mov esi, [r13 + 8]
    lea rdx, [rel iface_compositor]
    mov r8d, WL_ID_COMPOSITOR
    call wl_send_bind
    or dword [rbx + WL_GLOBALS_MASK], WLG_COMPOSITOR
    jmp .handled

.chk_g_shm:
    cmp dword [r13 + 12], 7     ; "wl_shm\0"
    jne .chk_g_xdg
    push r10
    push r11
    mov rdi, r11
    lea rsi, [rel iface_shm]
    mov edx, 7
    call str_ncmp
    pop r11
    pop r10
    test rax, rax
    jnz .chk_g_xdg
    mov rdi, rbx
    mov esi, [r13 + 8]
    lea rdx, [rel iface_shm]
    mov ecx, 1
    mov r8d, WL_ID_SHM
    call wl_send_bind
    or dword [rbx + WL_GLOBALS_MASK], WLG_SHM
    jmp .handled

.chk_g_xdg:
    cmp dword [r13 + 12], 12    ; "xdg_wm_base\0"
    jne .chk_g_seat
    push r10
    push r11
    mov rdi, r11
    lea rsi, [rel iface_xdg_wm_base]
    mov edx, 12
    call str_ncmp
    pop r11
    pop r10
    test rax, rax
    jnz .chk_g_seat
    mov ecx, r10d
    cmp ecx, 2
    jbe .vx_ok
    mov ecx, 2
.vx_ok:
    mov rdi, rbx
    mov esi, [r13 + 8]
    lea rdx, [rel iface_xdg_wm_base]
    mov r8d, WL_ID_XDG_WM_BASE
    call wl_send_bind
    or dword [rbx + WL_GLOBALS_MASK], WLG_XDG_WM_BASE
    jmp .handled

.chk_g_seat:
    cmp dword [r13 + 12], 8     ; "wl_seat\0"
    jne .chk_g_data_mgr
    push r10
    push r11
    mov rdi, r11
    lea rsi, [rel iface_seat]
    mov edx, 8
    call str_ncmp
    pop r11
    pop r10
    test rax, rax
    jnz .chk_g_data_mgr
    mov ecx, r10d
    cmp ecx, 5
    jbe .vs_ok
    mov ecx, 5
.vs_ok:
    mov rdi, rbx
    mov esi, [r13 + 8]
    lea rdx, [rel iface_seat]
    mov r8d, WL_ID_SEAT
    call wl_send_bind
    or dword [rbx + WL_GLOBALS_MASK], WLG_SEAT
    jmp .handled

.chk_g_data_mgr:
    cmp dword [r13 + 12], 23    ; "wl_data_device_manager\0"
    jne .handled
    push r10
    push r11
    mov rdi, r11
    lea rsi, [rel iface_data_mgr]
    mov edx, 23
    call str_ncmp
    pop r11
    pop r10
    test rax, rax
    jnz .handled
    mov rdi, rbx
    mov esi, [r13 + 8]
    lea rdx, [rel iface_data_mgr]
    mov ecx, 1
    mov r8d, WL_ID_DATA_MGR
    call wl_send_bind
    or dword [rbx + WL_GLOBALS_MASK], WLG_DATA_DEVICE_MGR
    jmp .handled

    ; --- wl_callback (id=10), op 0 = done ---
.chk_sync_cb:
    cmp r14d, WL_ID_SYNC_CB
    jne .chk_xdg_base
    cmp r15d, 0
    jne .handled
    mov dword [rbx + WL_SYNC_DONE], 1
    jmp .handled

    ; --- xdg_wm_base (id=5), op 0 = ping(serial) -> reply pong(serial) ---
.chk_xdg_base:
    cmp r14d, WL_ID_XDG_WM_BASE
    jne .chk_xdg_surf
    cmp r15d, 0
    jne .handled
    cmp edx, 12
    jb .handled
    mov dword [rsp + 0], WL_ID_XDG_WM_BASE
    mov dword [rsp + 4], (12 << 16) | 3     ; op 3 = pong
    mov eax, [r13 + 8]                      ; serial
    mov [rsp + 8], eax
    mov edi, [rbx + WL_FD]
    mov rsi, rsp
    mov edx, 12
    mov ecx, -1
    call wl_send_raw
    jmp .handled

    ; --- xdg_surface (id=8), op 0 = configure(serial) -> reply ack_configure(serial) ---
.chk_xdg_surf:
    cmp r14d, WL_ID_XDG_SURFACE
    jne .chk_xdg_top
    cmp r15d, 0
    jne .handled
    cmp edx, 12
    jb .handled
    mov dword [rsp + 0], WL_ID_XDG_SURFACE
    mov dword [rsp + 4], (12 << 16) | 4     ; op 4 = ack_configure
    mov eax, [r13 + 8]                      ; serial
    mov [rsp + 8], eax
    mov edi, [rbx + WL_FD]
    mov rsi, rsp
    mov edx, 12
    mov ecx, -1
    call wl_send_raw

    mov dword [rbx + WL_CONFIGURED], 1

    ; If xdg_toplevel sent new non-zero dimensions, emit EV_RESIZE
    test r12, r12
    jz .handled
    mov eax, [rbx + WL_PENDING_W]
    mov ecx, [rbx + WL_PENDING_H]
    mov dword [rbx + WL_PENDING_W], 0
    mov dword [rbx + WL_PENDING_H], 0
    test eax, eax
    jle .emit_expose
    test ecx, ecx
    jle .emit_expose
    cmp eax, [rbx + WL_WIDTH]
    jne .do_ev_resize
    cmp ecx, [rbx + WL_HEIGHT]
    je .emit_expose
.do_ev_resize:
    mov [rbx + WL_WIDTH], eax
    mov [rbx + WL_HEIGHT], ecx
    mov rdi, r12
    mov esi, EV_SIZE
    push rax
    push rcx
    call mem_zero
    pop rcx
    pop rax
    mov dword [r12 + EV_TYPE], EV_RESIZE
    mov [r12 + EV_W], eax
    mov [r12 + EV_H], ecx
    mov eax, 1
    jmp .ret

.emit_expose:
    mov rdi, r12
    mov esi, EV_SIZE
    call mem_zero
    mov dword [r12 + EV_TYPE], EV_EXPOSE
    mov eax, 1
    jmp .ret

    ; --- xdg_toplevel (id=9): op 0 = configure(w, h, states), op 1 = close() ---
.chk_xdg_top:
    cmp r14d, WL_ID_XDG_TOPLEVEL
    jne .chk_seat
    cmp r15d, 0
    je .top_configure
    cmp r15d, 1
    jne .handled
    ; close -> emit EV_CLOSE
    test r12, r12
    jz .handled
    mov rdi, r12
    mov esi, EV_SIZE
    call mem_zero
    mov dword [r12 + EV_TYPE], EV_CLOSE
    mov eax, 1
    jmp .ret
.top_configure:
    cmp edx, 16
    jb .handled
    mov eax, [r13 + 8]
    mov [rbx + WL_PENDING_W], eax
    mov eax, [r13 + 12]
    mov [rbx + WL_PENDING_H], eax
    jmp .handled

    ; --- wl_seat (id=6), op 0 = capabilities(caps) ---
.chk_seat:
    cmp r14d, WL_ID_SEAT
    jne .chk_pointer
    cmp r15d, 0
    jne .handled
    cmp edx, 12
    jb .handled
    mov r14d, [r13 + 8]         ; capabilities bitmask (1=pointer, 2=keyboard)
    test r14d, 1
    jz .seat_kbd
    test dword [rbx + WL_GLOBALS_MASK], WLG_POINTER
    jnz .seat_kbd
    or dword [rbx + WL_GLOBALS_MASK], WLG_POINTER
    mov dword [rsp + 0], WL_ID_SEAT
    mov dword [rsp + 4], (12 << 16) | 0     ; op 0 = get_pointer
    mov dword [rsp + 8], WL_ID_POINTER
    mov edi, [rbx + WL_FD]
    mov rsi, rsp
    mov edx, 12
    mov ecx, -1
    call wl_send_raw
.seat_kbd:
    test r14d, 2
    jz .handled
    test dword [rbx + WL_GLOBALS_MASK], WLG_KEYBOARD
    jnz .handled
    or dword [rbx + WL_GLOBALS_MASK], WLG_KEYBOARD
    mov dword [rsp + 0], WL_ID_SEAT
    mov dword [rsp + 4], (12 << 16) | 1     ; op 1 = get_keyboard
    mov dword [rsp + 8], WL_ID_KEYBOARD
    mov edi, [rbx + WL_FD]
    mov rsi, rsp
    mov edx, 12
    mov ecx, -1
    call wl_send_raw
    jmp .handled

    ; --- wl_pointer (id=13): enter(0), motion(2), button(3), axis(4) ---
.chk_pointer:
    cmp r14d, WL_ID_POINTER
    jne .chk_keyboard
    cmp r15d, 0                 ; enter(serial, surface, fixed x, fixed y)
    je .ptr_enter
    cmp r15d, 2                 ; motion(time, fixed x, fixed y)
    je .ptr_motion
    cmp r15d, 3                 ; button(serial, time, button, state)
    je .ptr_button
    cmp r15d, 4                 ; axis(time, axis, fixed value)
    je .ptr_axis
    jmp .handled

.ptr_enter:
    cmp edx, 24
    jb .handled
    mov eax, [r13 + 8]
    mov [rel g_wl_serial], eax
    mov eax, [r13 + 16]
    sar eax, 8
    mov [rbx + WL_PTR_X], eax
    mov eax, [r13 + 20]
    sar eax, 8
    mov [rbx + WL_PTR_Y], eax
    jmp .handled

.ptr_motion:
    cmp edx, 20
    jb .handled
    mov eax, [r13 + 12]
    sar eax, 8
    mov [rbx + WL_PTR_X], eax
    mov ecx, [r13 + 16]
    sar ecx, 8
    mov [rbx + WL_PTR_Y], ecx
    test r12, r12
    jz .handled
    mov rdi, r12
    mov esi, EV_SIZE
    call mem_zero
    mov dword [r12 + EV_TYPE], EV_MOUSE_MOVE
    mov eax, [rbx + WL_PTR_X]
    mov [r12 + EV_X], eax
    mov eax, [rbx + WL_PTR_Y]
    mov [r12 + EV_Y], eax
    mov eax, 1
    jmp .ret

.ptr_button:
    cmp edx, 24
    jb .handled
    mov eax, [r13 + 8]
    mov [rel g_wl_serial], eax
    test r12, r12
    jz .handled
    mov eax, [r13 + 16]         ; linux evdev button code
    mov ecx, 1
    cmp eax, BTN_LEFT
    je .btn_mapped
    mov ecx, 3
    cmp eax, BTN_RIGHT
    je .btn_mapped
    mov ecx, 2
    cmp eax, BTN_MIDDLE
    je .btn_mapped
    jmp .handled
.btn_mapped:
    push rcx
    mov rdi, r12
    mov esi, EV_SIZE
    call mem_zero
    pop rcx
    cmp dword [r13 + 20], 0     ; state == released
    je .btn_release
    mov dword [r12 + EV_TYPE], EV_MOUSE_DOWN
    jmp .btn_fill
.btn_release:
    mov dword [r12 + EV_TYPE], EV_MOUSE_UP
.btn_fill:
    mov [r12 + EV_BUTTON], ecx
    mov eax, [rbx + WL_PTR_X]
    mov [r12 + EV_X], eax
    mov eax, [rbx + WL_PTR_Y]
    mov [r12 + EV_Y], eax
    mov eax, 1
    jmp .ret

.ptr_axis:
    cmp edx, 20
    jb .handled
    cmp dword [r13 + 12], 0     ; vertical scroll axis
    jne .handled
    test r12, r12
    jz .handled
    mov eax, [r13 + 16]         ; wl_fixed_t delta
    test eax, eax
    jz .handled
    mov ecx, 5                  ; wheel down (positive delta)
    jns .axis_emit
    mov ecx, 4                  ; wheel up (negative delta)
.axis_emit:
    push rcx
    mov rdi, r12
    mov esi, EV_SIZE
    call mem_zero
    pop rcx
    mov dword [r12 + EV_TYPE], EV_MOUSE_DOWN
    mov [r12 + EV_BUTTON], ecx
    mov eax, [rbx + WL_PTR_X]
    mov [r12 + EV_X], eax
    mov eax, [rbx + WL_PTR_Y]
    mov [r12 + EV_Y], eax
    mov eax, 1
    jmp .ret

    ; --- wl_keyboard (id=14): key(3), modifiers(4) ---
.chk_keyboard:
    cmp r14d, WL_ID_KEYBOARD
    jne .handled
    cmp r15d, 0                 ; keymap(format, fd, size)
    je .kbd_keymap
    cmp r15d, 1                 ; enter(serial, surface, keys)
    je .kbd_enter
    cmp r15d, 4                 ; modifiers(serial, depressed, latched, locked, group)
    je .kbd_mods
    cmp r15d, 3                 ; key(serial, time, key, state)
    jne .handled
    cmp edx, 24
    jb .handled
    mov eax, [r13 + 8]
    mov [rel g_wl_serial], eax
    cmp dword [r13 + 20], 1     ; state == pressed
    jne .handled
    test r12, r12
    jz .handled

    ; Translate Linux evdev keycode in eax -> ASCII / UIKEY_*
    mov eax, [r13 + 16]
    cmp eax, 14
    je .k_bs
    cmp eax, 28
    je .k_enter
    cmp eax, 96
    je .k_enter
    cmp eax, 1
    je .k_esc
    cmp eax, 15
    je .k_tab
    cmp eax, 103
    je .k_up
    cmp eax, 108
    je .k_down
    cmp eax, 105
    je .k_left
    cmp eax, 106
    je .k_right
    cmp eax, 104
    je .k_pgup
    cmp eax, 109
    je .k_pgdn
    cmp eax, 102
    je .k_home
    cmp eax, 107
    je .k_end
    cmp eax, 111
    je .k_del
    cmp eax, 110
    je .k_insert
    cmp eax, 88
    je .k_f12

    cmp eax, 57
    ja .handled
    lea rcx, [rel evdev_lower]
    test dword [rbx + WL_MODS], MOD_SHIFT
    jz .k_tbl
    lea rcx, [rel evdev_upper]
.k_tbl:
    movzx eax, byte [rcx + rax]
    test eax, eax
    jz .handled
    jmp .k_emit

.k_bs:    mov eax, UIKEY_BACKSPACE
          jmp .k_emit
.k_enter: mov eax, UIKEY_ENTER
          jmp .k_emit
.k_esc:   mov eax, UIKEY_ESCAPE
          jmp .k_emit
.k_tab:   mov eax, UIKEY_TAB
          jmp .k_emit
.k_up:    mov eax, UIKEY_UP
          jmp .k_emit
.k_down:  mov eax, UIKEY_DOWN
          jmp .k_emit
.k_left:  mov eax, UIKEY_LEFT
          jmp .k_emit
.k_right: mov eax, UIKEY_RIGHT
          jmp .k_emit
.k_pgup:  mov eax, UIKEY_PGUP
          jmp .k_emit
.k_pgdn:  mov eax, UIKEY_PGDN
          jmp .k_emit
.k_home:  mov eax, UIKEY_HOME
          jmp .k_emit
.k_end:   mov eax, UIKEY_END
          jmp .k_emit
.k_del:   mov eax, UIKEY_DELETE
          jmp .k_emit
.k_insert: mov eax, UIKEY_INSERT
          jmp .k_emit
.k_f12:   mov eax, UIKEY_F12

.k_emit:
    push rax
    mov rdi, r12
    mov esi, EV_SIZE
    call mem_zero
    pop rax
    mov dword [r12 + EV_TYPE], EV_KEYPRESS
    mov [r12 + EV_KEY], eax
    mov ecx, [rbx + WL_MODS]
    mov [r12 + EV_MODS], ecx
    mov eax, 1
    jmp .ret

.kbd_mods:
    cmp edx, 24
    jb .handled
    mov eax, [r13 + 12]         ; mods_depressed (XKB standard bits: 0=Shift, 2=Ctrl, 3=Alt)
    xor ecx, ecx
    test eax, 1
    jz .km_ctrl
    or ecx, MOD_SHIFT
.km_ctrl:
    test eax, 4
    jz .km_alt
    or ecx, MOD_CTRL
.km_alt:
    test eax, 8
    jz .km_store
    or ecx, MOD_ALT
.km_store:
    mov [rbx + WL_MODS], ecx
    jmp .handled

.kbd_keymap:
    mov edi, [rel g_wl_rx_fd]
    test edi, edi
    js .handled
    call sys_close
    mov dword [rel g_wl_rx_fd], -1
    jmp .handled

.kbd_enter:
    cmp edx, 16
    jb .handled
    mov eax, [r13 + 8]
    mov [rel g_wl_serial], eax
    jmp .handled

; --- wl_data_device events ---
.chk_data_device:
    cmp r15d, 0                 ; data_offer(new_id)
    je .dd_offer
    cmp r15d, 5                 ; selection(offer id / null)
    je .dd_selection
    jmp .handled
.dd_offer:
    cmp edx, 12
    jb .handled
    mov eax, [r13 + 8]
    mov [rel g_wl_offer_id], eax
    mov dword [rel g_wl_offer_mask], 0
    jmp .handled
.dd_selection:
    cmp edx, 12
    jb .handled
    mov dword [rel g_wl_owns], 0
    mov eax, [r13 + 8]
    test eax, eax
    jz .dd_sel_clear
    mov [rel g_wl_offer_id], eax
    jmp .handled
.dd_sel_clear:
    mov dword [rel g_wl_offer_id], 0
    mov dword [rel g_wl_offer_mask], 0
    jmp .handled

; --- wl_data_offer events (op 0 = offer(mime)) ---
.handle_data_offer:
    cmp r15d, 0
    jne .handled
    cmp edx, 16
    jb .handled
    mov eax, [r13 + 8]          ; wire string length incl NUL
    test eax, eax
    jz .handled
    dec eax
    lea rdi, [r13 + 12]
    cmp eax, 24
    jne .do_chk_plain
    lea rsi, [rel mime_utf8]
    mov edx, 24
    call str_ncmp
    test rax, rax
    jnz .handled
    or dword [rel g_wl_offer_mask], 1
    jmp .handled
.do_chk_plain:
    cmp eax, 10
    jne .do_chk_u8s
    lea rsi, [rel mime_plain]
    mov edx, 10
    call str_ncmp
    test rax, rax
    jnz .handled
    or dword [rel g_wl_offer_mask], 2
    jmp .handled
.do_chk_u8s:
    cmp eax, 11
    jne .handled
    lea rsi, [rel mime_utf8_string]
    mov edx, 11
    call str_ncmp
    test rax, rax
    jnz .handled
    or dword [rel g_wl_offer_mask], 4
    jmp .handled

; --- our wl_data_source events ---
.handle_data_source:
    cmp r15d, 1                 ; send(mime, fd)
    je .ds_send
    cmp r15d, 2                 ; cancelled()
    je .ds_cancelled
    jmp .handled
.ds_send:
    mov r14d, [rel g_wl_rx_fd]
    test r14d, r14d
    js .handled
    xor edi, edi
    call clipboard_local_get    ; rax=ptr, edx=len
    mov dword [rel g_wl_rx_fd], -1
    test edx, edx
    jle .ds_close
    mov rdi, r14
    mov rsi, rax
    mov edx, edx
    call sys_write_all
.ds_close:
    mov edi, r14d
    call sys_close
    jmp .handled
.ds_cancelled:
    mov r14d, [rel g_wl_src_id]
    test r14d, r14d
    jz .handled
    mov dword [rel g_wl_src_id], 0
    mov dword [rel g_wl_owns], 0
    mov dword [rsp + 0], r14d
    mov dword [rsp + 4], (8 << 16) | 1  ; wl_data_source.destroy
    mov edi, [rel g_wl_fd]
    mov rsi, rsp
    mov edx, 8
    mov ecx, -1
    call wl_send_raw
    jmp .handled

.bad_msg:
    ; Malformed packet length -> flush buffer
    mov dword [rbx + WL_RX_OFF], 0
    mov dword [rbx + WL_RX_LEN], 0
.need_more:
    mov eax, -1
    jmp .ret
.handled:
    xor eax, eax
.ret:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; wl_is_available(rdi=envp) -> eax = 1 if $WAYLAND_DISPLAY & $XDG_RUNTIME_DIR set
;                              and socket exists, else 0
; ============================================================================
wl_is_available:
    sub rsp, 264                ; [rsp+0..111]=path_buf, [rsp+112..255]=statbuf(144)

    lea rsi, [rsp + 0]
    mov edx, 1                  ; require both WAYLAND_DISPLAY and XDG_RUNTIME_DIR
    call wl_build_sock_path
    test rax, rax
    jz .no

    lea rdi, [rsp + 0]
    lea rsi, [rsp + 112]
    call sys_stat
    test rax, rax
    js .no

    mov eax, 1
    add rsp, 264
    ret
.no:
    xor eax, eax
    add rsp, 264
    ret

; ============================================================================
; wl_connect(rdi=wl_state_ptr, esi=width, edx=height, rcx=envp) -> rax = 0 ok, -1 err
; Connects to Wayland compositor, binds globals, creates xdg_toplevel window,
; and sets up zero-copy wl_shm memfd buffer.
; ============================================================================
wl_connect:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 200
    ; [rbp -  48] = envp
    ; [rbp - 160] = sockaddr_un (112 bytes: rbp-160..rbp-49)
    ; [rbp - 224] = wire scratch (64 bytes: rbp-224..rbp-161)
    ; [rbp - 232] = pollfd (8 bytes: rbp-232..rbp-225)

    mov rbx, rdi                ; wl_state_ptr
    mov r12d, esi               ; width
    mov r13d, edx               ; height
    mov [rbp - 48], rcx         ; envp

    ; Zero WlState (96 bytes)
    mov rdi, rbx
    mov esi, WL_SIZE
    call mem_zero
    mov dword [rbx + WL_FD], -1
    mov dword [rbx + WL_MEMFD], -1
    mov dword [rel g_wl_fd], -1
    mov dword [rel g_wl_rx_fd], -1
    mov dword [rel g_wl_serial], 0
    mov dword [rel g_wl_owns], 0
    mov dword [rel g_wl_offer_id], 0
    mov dword [rel g_wl_offer_mask], 0
    mov dword [rel g_wl_src_id], 0
    mov dword [rel g_wl_next_id], 100
    mov dword [rel g_wl_data_ready], 0

    test r12d, r12d
    jg .w_ok
    mov r12d, ASSEMBLIUM_DEFAULT_W
.w_ok:
    test r13d, r13d
    jg .h_ok
    mov r13d, ASSEMBLIUM_DEFAULT_H
.h_ok:
    mov [rbx + WL_WIDTH], r12d
    mov [rbx + WL_HEIGHT], r13d

    ; 1. Build socket path into sockaddr_un.sun_path
    lea rdi, [rbp - 160]
    mov esi, 112
    call mem_zero
    mov word [rbp - 160], AF_UNIX

    mov rdi, [rbp - 48]         ; envp
    lea rsi, [rbp - 160 + 2]    ; sun_path
    xor edx, edx                ; allow fallback "wayland-0"
    call wl_build_sock_path
    test rax, rax
    jz .fail
    mov r14, rax                ; path_len

    ; 2. Connect AF_UNIX SOCK_STREAM socket
    mov edi, AF_UNIX
    mov esi, SOCK_STREAM
    xor edx, edx
    call sys_socket
    test rax, rax
    js .fail
    mov [rbx + WL_FD], eax
    mov [rel g_wl_fd], eax

    mov edi, eax
    lea rsi, [rbp - 160]
    lea edx, [r14d + 3]         ; 2 (family) + path_len + 1 (NUL)
    call sys_connect
    test rax, rax
    js .fail

    ; 3. Allocate 4KB receive buffer
    mov edi, WL_RX_CAP
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rbx + WL_RX_BUF], rax

    ; 4. Send wl_display.get_registry(2) + wl_display.sync(10)
    lea r14, [rbp - 224]
    ; get_registry (id=1, op=1, size=12, new_id=2)
    mov dword [r14 + 0], WL_ID_DISPLAY
    mov dword [r14 + 4], (12 << 16) | 1
    mov dword [r14 + 8], WL_ID_REGISTRY
    ; sync (id=1, op=0, size=12, new_id=10)
    mov dword [r14 + 12], WL_ID_DISPLAY
    mov dword [r14 + 16], (12 << 16) | 0
    mov dword [r14 + 20], WL_ID_SYNC_CB

    mov edi, [rbx + WL_FD]
    mov rsi, r14
    mov edx, 24
    mov ecx, -1
    call wl_send_raw
    test rax, rax
    js .fail

    ; 5. Roundtrip: process registry globals until wl_callback(10).done
.sync_loop:
    cmp dword [rbx + WL_SYNC_DONE], 0
    jne .sync_done
    mov rdi, rbx
    xor esi, esi
    call wl_dispatch_one
    test eax, eax
    jns .sync_loop

    ; Poll for more bytes from compositor (2000ms timeout)
    mov eax, [rbx + WL_FD]
    mov [rbp - 232], eax
    mov word [rbp - 228], POLLIN
    mov word [rbp - 226], 0
    lea rdi, [rbp - 232]
    mov esi, 1
    mov edx, 2000
    call sys_poll
    cmp rax, -EINTR
    je .sync_loop
    test rax, rax
    jle .fail

    mov rdi, rbx
    call wl_recv_more
    test rax, rax
    jle .fail
    jmp .sync_loop

.sync_done:
    ; Require at least wl_compositor and wl_shm
    mov eax, [rbx + WL_GLOBALS_MASK]
    and eax, (WLG_COMPOSITOR | WLG_SHM)
    cmp eax, (WLG_COMPOSITOR | WLG_SHM)
    jne .fail

    ; Create wl_data_device(16) if data manager + seat are available
    test dword [rbx + WL_GLOBALS_MASK], WLG_DATA_DEVICE_MGR
    jz .no_data_device
    test dword [rbx + WL_GLOBALS_MASK], WLG_SEAT
    jz .no_data_device
    mov dword [r14 + 0], WL_ID_DATA_MGR
    mov dword [r14 + 4], (16 << 16) | 1     ; op 1 = get_data_device
    mov dword [r14 + 8], WL_ID_DATA_DEVICE
    mov dword [r14 + 12], WL_ID_SEAT
    mov edi, [rbx + WL_FD]
    mov rsi, r14
    mov edx, 16
    mov ecx, -1
    call wl_send_raw
    test rax, rax
    js .fail
    mov dword [rel g_wl_data_ready], 1
.no_data_device:

    ; 6. wl_compositor(3).create_surface(id=7) [op 0]
    mov dword [r14 + 0], WL_ID_COMPOSITOR
    mov dword [r14 + 4], (12 << 16) | 0
    mov dword [r14 + 8], WL_ID_SURFACE
    mov edi, [rbx + WL_FD]
    mov rsi, r14
    mov edx, 12
    mov ecx, -1
    call wl_send_raw
    test rax, rax
    js .fail

    ; 7. If xdg_wm_base bound, create xdg_surface(8) + xdg_toplevel(9) + title + initial commit
    test dword [rbx + WL_GLOBALS_MASK], WLG_XDG_WM_BASE
    jz .setup_shm

    ; xdg_wm_base(5).get_xdg_surface(id=8, surface=7) [op 2]
    mov dword [r14 + 0], WL_ID_XDG_WM_BASE
    mov dword [r14 + 4], (16 << 16) | 2
    mov dword [r14 + 8], WL_ID_XDG_SURFACE
    mov dword [r14 + 12], WL_ID_SURFACE
    ; xdg_surface(8).get_toplevel(id=9) [op 1]
    mov dword [r14 + 16], WL_ID_XDG_SURFACE
    mov dword [r14 + 20], (12 << 16) | 1
    mov dword [r14 + 24], WL_ID_XDG_TOPLEVEL

    mov edi, [rbx + WL_FD]
    mov rsi, r14
    mov edx, 28
    mov ecx, -1
    call wl_send_raw
    test rax, rax
    js .fail

    ; Set default window title
    mov rdi, rbx
    lea rsi, [rel wl_default_title]
    mov edx, 10
    call wl_set_title

    ; Initial empty commit on wl_surface(7) so compositor sends xdg_surface.configure
    mov dword [r14 + 0], WL_ID_SURFACE
    mov dword [r14 + 4], (8 << 16) | 6      ; op 6 = commit
    mov edi, [rbx + WL_FD]
    mov rsi, r14
    mov edx, 8
    mov ecx, -1
    call wl_send_raw
    test rax, rax
    js .fail

.setup_shm:
    ; 8. Zero-copy wl_shm: memfd + MAP_SHARED + wl_shm.create_pool(SCM_RIGHTS) + create_buffer
    mov eax, r12d
    imul eax, r13d
    shl rax, 2
    add rax, 4095
    and rax, ~4095
    mov [rbx + WL_SHM_SIZE], rax
    mov r15, rax                ; shm_size

    lea rdi, [rel wl_memfd_name]
    mov rsi, r15
    call ipc_create_memfd
    test rax, rax
    js .fail
    mov [rbx + WL_MEMFD], eax

    xor edi, edi
    mov rsi, r15
    mov edx, PROT_RW
    mov ecx, MAP_SHARED
    mov r8d, [rbx + WL_MEMFD]
    xor r9d, r9d
    call sys_mmap
    cmp rax, -4096
    jae .fail
    mov [rbx + WL_SHM_PTR], rax

    ; wl_shm(4).create_pool(id=11, fd=memfd, size=shm_size) [op 0]
    mov dword [r14 + 0], WL_ID_SHM
    mov dword [r14 + 4], (16 << 16) | 0
    mov dword [r14 + 8], WL_ID_SHM_POOL
    mov [r14 + 12], r15d
    mov edi, [rbx + WL_FD]
    mov rsi, r14
    mov edx, 16
    mov ecx, [rbx + WL_MEMFD]   ; SCM_RIGHTS fd
    call wl_send_raw
    test rax, rax
    js .fail

    ; wl_shm_pool(11).create_buffer(id=12, offset=0, w, h, stride=w*4, format=0 ARGB8888) [op 0]
    mov dword [r14 + 0], WL_ID_SHM_POOL
    mov dword [r14 + 4], (32 << 16) | 0
    mov dword [r14 + 8], WL_ID_BUFFER
    mov dword [r14 + 12], 0     ; offset
    mov [r14 + 16], r12d        ; width
    mov [r14 + 20], r13d        ; height
    mov eax, r12d
    shl eax, 2
    mov [r14 + 24], eax         ; stride
    mov dword [r14 + 28], 0     ; WL_SHM_FORMAT_ARGB8888
    mov edi, [rbx + WL_FD]
    mov rsi, r14
    mov edx, 32
    mov ecx, -1
    call wl_send_raw
    test rax, rax
    js .fail

    mov dword [rbx + WL_FLAGS], 1   ; emit initial EV_EXPOSE
    xor eax, eax
    jmp .ret

.fail:
    mov rdi, rbx
    call wl_close
    mov rax, -1
.ret:
    add rsp, 200
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; wl_set_title(rdi=wl_state_ptr, rsi=title_ptr, rdx=title_len)
; Sends xdg_toplevel(9).set_title(string) [opcode 2].
; ============================================================================
wl_set_title:
    test rdi, rdi
    jz .ret_now
    cmp dword [rdi + WL_FD], 0
    jl .ret_now
    test dword [rdi + WL_GLOBALS_MASK], WLG_XDG_WM_BASE
    jz .ret_now
    test rsi, rsi
    jz .ret_now

    push rbx
    push r12
    push r13
    sub rsp, 288                ; 12-byte hdr + up to 240-byte title + NUL + pad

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

    lea rax, [r13 + 1]          ; str_len including NUL
    lea rcx, [rax + 3]
    and rcx, ~3                 ; padded str len
    add rcx, 12                 ; total message size

    mov dword [rsp + 0], WL_ID_XDG_TOPLEVEL
    mov edx, ecx
    shl edx, 16
    or edx, 2                   ; op 2 = set_title
    mov [rsp + 4], edx
    mov [rsp + 8], eax          ; len_with_nul

    push rcx
    lea rdi, [rsp + 12 + 8]     ; rsp + 12
    mov rsi, r12
    mov rdx, r13
    call mem_copy
    pop rdx                     ; total bytes

    mov edi, [rbx + WL_FD]
    mov rsi, rsp
    mov ecx, -1
    call wl_send_raw

    add rsp, 288
    pop r13
    pop r12
    pop rbx
.ret_now:
    ret

; ============================================================================
; wl_present(rdi=wl_state_ptr, rsi=fb_ptr) -> rax = 0 ok, -1 err
; Copies/presents framebuffer pixels via wl_shm buffer + attach + damage + commit.
; ============================================================================
wl_present:
    test rdi, rdi
    jz .err_early
    test rsi, rsi
    jz .err_early
    cmp dword [rdi + WL_FD], 0
    jl .err_early
    cmp qword [rdi + WL_SHM_PTR], 0
    je .err_early
    cmp qword [rsi + FB_PIXELS], 0
    je .err_early

    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64                 ; 52-byte wire batch (attach 20 + damage 24 + commit 8)

    mov rbx, rdi                ; wl
    mov r12, rsi                ; fb_ptr

    mov rsi, [r12 + FB_PIXELS]
    mov rdi, [rbx + WL_SHM_PTR]
    cmp rdi, rsi
    je .send_commit             ; already zero-copy shared buffer

    ; Row-clipped copy from fb to wl_shm buffer
    mov r13d, [r12 + FB_WIDTH]
    cmp r13d, [rbx + WL_WIDTH]
    jle .cw_ok
    mov r13d, [rbx + WL_WIDTH]
.cw_ok:
    mov r14d, [r12 + FB_HEIGHT]
    cmp r14d, [rbx + WL_HEIGHT]
    jle .ch_ok
    mov r14d, [rbx + WL_HEIGHT]
.ch_ok:
    test r13d, r13d
    jle .send_commit
    test r14d, r14d
    jle .send_commit

    ; Fast path if widths match
    mov eax, [r12 + FB_WIDTH]
    cmp eax, [rbx + WL_WIDTH]
    jne .row_copy
    mov eax, r13d
    imul eax, r14d
    shl rax, 2
    cmp rax, [rbx + WL_SHM_SIZE]
    jbe .fast_sz_ok
    mov rax, [rbx + WL_SHM_SIZE]
.fast_sz_ok:
    mov rdx, rax
    call mem_copy
    jmp .send_commit

.row_copy:
    mov r8d, [r12 + FB_STRIDE]  ; src stride
    mov r9d, [rbx + WL_WIDTH]
    shl r9d, 2                  ; dst stride
    mov r15d, r13d
    shl r15d, 2                 ; copy bytes per row
.rc_loop:
    push rdi
    push rsi
    push r8
    push r9
    mov rdx, r15
    call mem_copy
    pop r9
    pop r8
    pop rsi
    pop rdi
    add rdi, r9
    add rsi, r8
    dec r14d
    jnz .rc_loop

.send_commit:
    ; Batch: wl_surface(7).attach(12, 0, 0) [20B] + damage(0, 0, w, h) [24B] + commit() [8B] = 52B
    ; attach (op 1)
    mov dword [rsp + 0], WL_ID_SURFACE
    mov dword [rsp + 4], (20 << 16) | 1
    mov dword [rsp + 8], WL_ID_BUFFER
    mov dword [rsp + 12], 0
    mov dword [rsp + 16], 0
    ; damage (op 2)
    mov dword [rsp + 20], WL_ID_SURFACE
    mov dword [rsp + 24], (24 << 16) | 2
    mov dword [rsp + 28], 0
    mov dword [rsp + 32], 0
    mov eax, [rbx + WL_WIDTH]
    mov [rsp + 36], eax
    mov eax, [rbx + WL_HEIGHT]
    mov [rsp + 40], eax
    ; commit (op 6)
    mov dword [rsp + 44], WL_ID_SURFACE
    mov dword [rsp + 48], (8 << 16) | 6

    mov edi, [rbx + WL_FD]
    mov rsi, rsp
    mov edx, 52
    mov ecx, -1
    call wl_send_raw
    test rax, rax
    js .fail

    xor eax, eax
    jmp .done
.fail:
    mov rax, -1
.done:
    add rsp, 64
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
; wl_poll_event(rdi=wl_state_ptr, esi=extra_fd, edx=timeout_ms, rcx=ev_out) -> rax
; Same contract as x11_poll_event:
;   1 = Wayland event written to ev_out
;   2 = extra_fd readable
;   0 = timeout
;  -1 = error / disconnect
; ============================================================================
wl_poll_event:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 24                 ; [rsp+0..15]=pollfd[2]

    mov rbx, rdi                ; wl
    mov r12d, esi               ; extra_fd
    mov r13d, edx               ; timeout_ms
    mov r14, rcx                ; ev_out

    test rbx, rbx
    jz .err
    cmp dword [rbx + WL_FD], 0
    jl .err

    ; Emit one initial EV_EXPOSE right after connect
    test dword [rbx + WL_FLAGS], 1
    jz .drain_buffered
    and dword [rbx + WL_FLAGS], ~1
    test r14, r14
    jz .drain_buffered
    mov rdi, r14
    mov esi, EV_SIZE
    call mem_zero
    mov dword [r14 + EV_TYPE], EV_EXPOSE
    mov eax, 1
    jmp .done

.drain_buffered:
    mov rdi, rbx
    mov rsi, r14
    call wl_dispatch_one
    cmp eax, 1
    je .done                    ; UI event ready
    cmp eax, 0
    je .drain_buffered          ; protocol event handled; check next buffered msg

.poll_again:
    mov eax, [rbx + WL_FD]
    mov [rsp + 0], eax
    mov word [rsp + 4], POLLIN
    mov word [rsp + 6], 0
    mov esi, 1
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

    ; Check Wayland socket revents
    movzx eax, word [rsp + 6]
    test eax, POLLIN
    jnz .read_wl
    test eax, (POLLERR | POLLHUP)
    jnz .err

    ; Check extra_fd revents
    test r12d, r12d
    js .timeout
    movzx eax, word [rsp + 14]
    test eax, (POLLIN | POLLERR | POLLHUP)
    jnz .extra_ready
    jmp .timeout

.read_wl:
    mov rdi, rbx
    call wl_recv_more
    test rax, rax
    jle .err
    xor r13d, r13d              ; subsequent poll is non-blocking
    jmp .drain_buffered

.extra_ready:
    mov eax, 2
    jmp .done
.timeout:
    xor eax, eax
    jmp .done
.err:
    mov rax, -1
.done:
    add rsp, 24
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal helper: wl_send_str_req(edi=obj, esi=op, rdx=str, ecx=len, r8d=fd_or_-1)
; Sends a Wayland request carrying one string argument (plus optional fd).
; ============================================================================
wl_send_str_req:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64

    mov ebx, edi                ; obj id
    mov r12d, esi               ; opcode
    mov r13, rdx                ; str ptr
    mov r14d, ecx               ; str len (without NUL)
    mov r15d, r8d               ; fd or -1

    lea eax, [r14d + 1]         ; wire string len incl NUL
    lea ecx, [eax + 3]
    and ecx, ~3                 ; padded len
    lea edx, [ecx + 12]         ; total msg size

    mov dword [rsp + 0], ebx
    mov eax, edx
    shl eax, 16
    or eax, r12d
    mov [rsp + 4], eax
    lea eax, [r14d + 1]
    mov [rsp + 8], eax

    mov [rsp + 60], edx         ; save total msg size
    lea rdi, [rsp + 12]
    mov esi, 44
    call mem_zero
    lea rdi, [rsp + 12]
    mov rsi, r13
    mov edx, r14d
    call mem_copy

    mov edx, [rsp + 60]
    mov edi, [rel g_wl_fd]
    mov rsi, rsp
    mov ecx, r15d
    call wl_send_raw

    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; wl_clipboard_set(edi=which, rsi=ptr, edx=len) -> eax=0
; Publishes local clipboard text as the Wayland selection (CLIPBOARD only).
; ============================================================================
wl_clipboard_set:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32

    cmp edi, 0
    jne .done
    cmp dword [rel g_wl_fd], 0
    jl .done
    cmp dword [rel g_wl_data_ready], 0
    je .done

    mov r15d, [rel g_wl_next_id]
    lea eax, [r15d + 1]
    mov [rel g_wl_next_id], eax
    mov r14d, [rel g_wl_src_id] ; old source

    ; manager.create_data_source(new_id=r15)
    mov dword [rsp + 0], WL_ID_DATA_MGR
    mov dword [rsp + 4], (12 << 16) | 0
    mov [rsp + 8], r15d
    mov edi, [rel g_wl_fd]
    mov rsi, rsp
    mov edx, 12
    mov ecx, -1
    call wl_send_raw
    test rax, rax
    js .done

    ; Offer MIME types
    mov edi, r15d
    xor esi, esi
    lea rdx, [rel mime_utf8]
    mov ecx, 24
    mov r8d, -1
    call wl_send_str_req
    mov edi, r15d
    xor esi, esi
    lea rdx, [rel mime_plain]
    mov ecx, 10
    mov r8d, -1
    call wl_send_str_req
    mov edi, r15d
    xor esi, esi
    lea rdx, [rel mime_utf8_string]
    mov ecx, 11
    mov r8d, -1
    call wl_send_str_req

    ; data_device.set_selection(source, serial)
    mov dword [rsp + 0], WL_ID_DATA_DEVICE
    mov dword [rsp + 4], (16 << 16) | 1
    mov [rsp + 8], r15d
    mov eax, [rel g_wl_serial]
    mov [rsp + 12], eax
    mov edi, [rel g_wl_fd]
    mov rsi, rsp
    mov edx, 16
    mov ecx, -1
    call wl_send_raw
    test rax, rax
    js .done

    mov [rel g_wl_src_id], r15d
    mov dword [rel g_wl_owns], 1

    ; Destroy previous source if any
    test r14d, r14d
    jz .done
    mov dword [rsp + 0], r14d
    mov dword [rsp + 4], (8 << 16) | 1      ; destroy
    mov edi, [rel g_wl_fd]
    mov rsi, rsp
    mov edx, 8
    mov ecx, -1
    call wl_send_raw

.done:
    xor eax, eax
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; wl_clipboard_get(edi=which, rsi=out, edx=cap) -> eax=len, -1 none/err, -2 self-owned
; Requests selection data into a memfd and waits up to ~250ms for the source.
; ============================================================================
wl_clipboard_get:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48                 ; [rsp+0..15]=timespec, [rsp+16..]=temp mime ptr

    mov ebx, edi
    mov r12, rsi                ; out
    mov r13d, edx               ; cap
    cmp ebx, 0
    jne .fail
    cmp dword [rel g_wl_fd], 0
    jl .fail
    cmp dword [rel g_wl_owns], 0
    jne .self_owned
    mov eax, [rel g_wl_offer_id]
    test eax, eax
    jz .fail
    cmp dword [rel g_wl_offer_mask], 0
    je .fail
    test r12, r12
    jz .fail
    test r13d, r13d
    jle .fail
    cmp r13d, 16384
    jbe .cap_ok
    mov r13d, 16384
.cap_ok:
    ; Choose MIME type
    test dword [rel g_wl_offer_mask], 1
    jz .try_plain
    lea r14, [rel mime_utf8]
    mov r15d, 24
    jmp .have_mime
.try_plain:
    test dword [rel g_wl_offer_mask], 2
    jz .try_u8s
    lea r14, [rel mime_plain]
    mov r15d, 10
    jmp .have_mime
.try_u8s:
    lea r14, [rel mime_utf8_string]
    mov r15d, 11
.have_mime:
    ; Create empty memfd to receive clipboard payload
    lea rdi, [rel wl_memfd_name]
    xor esi, esi
    call ipc_create_memfd
    test rax, rax
    js .fail
    mov [rsp + 16], eax         ; fd

    ; data_offer.receive(mime, fd)
    mov edi, [rel g_wl_offer_id]
    mov esi, 1
    mov rdx, r14
    mov ecx, r15d
    mov r8d, [rsp + 16]
    call wl_send_str_req
    test rax, rax
    js .close_fail

    ; Wait for data to appear (size stable > 0) up to 250ms
    call sys_now_us
    add rax, 250000
    mov [rsp + 24], rax         ; deadline
    mov dword [rsp + 32], -1    ; prev size
    mov r14d, 0                 ; final size

.wait_loop:
    mov edi, [rsp + 16]
    xor esi, esi
    mov edx, 2                  ; SEEK_END
    call sys_lseek
    test rax, rax
    jle .wait_sleep
    mov r15d, eax               ; current size
    cmp r15d, [rsp + 32]
    jne .size_changed
    mov r14d, r15d
    jmp .wait_done
.size_changed:
    mov [rsp + 32], r15d
.wait_sleep:
    mov qword [rsp + 0], 0
    mov qword [rsp + 8], 2000000 ; 2 ms
    lea rdi, [rsp + 0]
    xor esi, esi
    call sys_nanosleep
    call sys_now_us
    cmp rax, [rsp + 24]
    jb .wait_loop
    mov edi, [rsp + 16]
    xor esi, esi
    mov edx, 2
    call sys_lseek
    test rax, rax
    jle .wait_done
    mov r14d, eax
.wait_done:
    test r14d, r14d
    jle .close_fail

    ; Seek to start and read min(size, cap)
    mov edi, [rsp + 16]
    xor esi, esi
    xor edx, edx                ; SEEK_SET
    call sys_lseek
    mov eax, r14d
    cmp eax, r13d
    jbe .rd_len
    mov eax, r13d
.rd_len:
    mov [rsp + 36], eax
    mov edi, [rsp + 16]
    mov rsi, r12
    mov edx, eax
    call sys_read_full
    mov ecx, [rsp + 36]
    test rax, rax
    jle .close_fail
    cmp rax, rcx
    jbe .rd_ok
    mov rax, rcx
.rd_ok:
    mov r14d, eax
    mov edi, [rsp + 16]
    call sys_close
    mov eax, r14d
    jmp .out

.close_fail:
    mov edi, [rsp + 16]
    call sys_close
.fail:
    mov eax, -1
    jmp .out
.self_owned:
    mov eax, -2
.out:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; wl_close(rdi=wl_state_ptr)
; Destroys Wayland buffer/pool/surface, closes socket & memfd, unmaps SHM & rx buf.
; ============================================================================
wl_close:
    test rdi, rdi
    jz .ret_now
    push rbx
    sub rsp, 32

    mov rbx, rdi
    mov dword [rel g_wl_fd], -1
    mov dword [rel g_wl_data_ready], 0
    mov dword [rel g_wl_owns], 0
    mov dword [rel g_wl_src_id], 0
    mov dword [rel g_wl_offer_id], 0
    mov dword [rel g_wl_offer_mask], 0
    mov edi, [rel g_wl_rx_fd]
    test edi, edi
    js .rx_fd_done
    call sys_close
    mov dword [rel g_wl_rx_fd], -1
.rx_fd_done:
    mov eax, [rbx + WL_FD]
    test eax, eax
    js .close_shm

    ; Best-effort destroy buffer(12), pool(11), surface(7)
    mov dword [rsp + 0], WL_ID_BUFFER
    mov dword [rsp + 4], (8 << 16) | 0      ; wl_buffer.destroy
    mov dword [rsp + 8], WL_ID_SHM_POOL
    mov dword [rsp + 12], (8 << 16) | 1     ; wl_shm_pool.destroy
    mov dword [rsp + 16], WL_ID_SURFACE
    mov dword [rsp + 20], (8 << 16) | 0     ; wl_surface.destroy
    mov edi, eax
    mov rsi, rsp
    mov edx, 24
    mov ecx, -1
    call wl_send_raw

    mov edi, [rbx + WL_FD]
    call sys_close
    mov dword [rbx + WL_FD], -1

.close_shm:
    mov rdi, [rbx + WL_SHM_PTR]
    test rdi, rdi
    jz .close_memfd
    mov rsi, [rbx + WL_SHM_SIZE]
    call sys_munmap
    mov qword [rbx + WL_SHM_PTR], 0
    mov qword [rbx + WL_SHM_SIZE], 0

.close_memfd:
    mov edi, [rbx + WL_MEMFD]
    test edi, edi
    js .free_rx
    call sys_close
    mov dword [rbx + WL_MEMFD], -1

.free_rx:
    mov rdi, [rbx + WL_RX_BUF]
    test rdi, rdi
    jz .done
    mov rsi, WL_RX_CAP
    call mem_free_pages
    mov qword [rbx + WL_RX_BUF], 0
    mov dword [rbx + WL_RX_OFF], 0
    mov dword [rbx + WL_RX_LEN], 0

.done:
    add rsp, 32
    pop rbx
.ret_now:
    ret
