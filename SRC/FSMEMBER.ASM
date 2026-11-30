; Optional filesystem members. One native SendMessage entry, stack scratch.
; Read: AX destination, CX capacity including NUL, BX descriptor, DX mode
; (0 Text, 1 Drive, 2 Pattern, 3 Path, 4 drive root, 5 selected dir).
; Write: AX source,
; BX descriptor. Native list strings are bounded before LB_GETTEXT.
start:
fs_read:
    push bp
    mov bp,sp
    sub sp,16
    push ax
    push cx
    push dx
    push bx
    sub sp,68 ; candidate absolute path, below saved arguments
    mov di,ax
    mov byte ptr [di],0
    cmp dx,2
    jb fs_read_native
    cmp dx,4
    jae fs_read_native
    mov si,word ptr [bx+6]
    cmp dx,2
    je fs_read_copy
    add si,15
    jmp fs_read_copy
fs_read_native:
    mov dx,1033 ; LB_GETCURSEL
    xor ax,ax
    call fs_send_zero
    cmp ax,65535
    je fs_read_done
    push ax
    mov dx,1035 ; LB_GETTEXTLEN
    mov bx,word ptr [bp-24]
    call fs_send_zero
    pop cx
    cmp ax,15
    ja fs_read_done
    mov bx,word ptr [bp-24]
    push word ptr [bx]
    @PUSH 1034 ; LB_GETTEXT
    push cx
    push ss
    mov ax,bp
    sub ax,16
    push ax
    @CALL USER 111
    push ss
    pop ds
    cmp ax,15
    ja fs_read_done
    mov si,bp
    sub si,16
    mov bx,si
    add bx,ax
    mov byte ptr [bx],0
    cmp word ptr [bp-22],0
    je fs_read_copy
    cmp word ptr [bp-22],5
    je fs_selected_dir
    ; DDL_DRIVES displays [-c-]; normalize to C: for Drive.
    cmp ax,5
    jne fs_read_done
    cmp word ptr [si],11611 ; '[-'
    jne fs_read_done
    cmp word ptr [si+3],23853 ; '-]'
    jne fs_read_done
    mov al,byte ptr [si+2]
    and al,223
    cmp al,65
    jb fs_read_done
    cmp al,90
    ja fs_read_done
    mov byte ptr [si],al
    mov word ptr [si+1],58
    cmp word ptr [bp-22],4
    jne fs_read_copy
    mov word ptr [si+2],92
    jmp fs_read_copy
; Native DDL_DIRECTORY names are bracketed. Return absolute candidate
; (including .. for parent); assigning Path normalizes and validates it.
fs_selected_dir:
    cmp ax,3
    jb fs_read_done
    cmp byte ptr [si],91
    jne fs_read_done
    cmp byte ptr [bx-1],93
    jne fs_read_done
    mov byte ptr [bx-1],0
    mov bx,word ptr [bp-24]
    mov si,word ptr [bx+6]
    add si,15
    lea di,[bp-92]
    mov cx,66
    cmp byte ptr [si],0
    je fs_read_done
fs_selected_base:
    lodsb
    or al,al
    jz fs_selected_join
    mov byte ptr [di],al
    inc di
    loop fs_selected_base
    jmp fs_read_done
fs_selected_join:
    cmp byte ptr [di-1],92
    je fs_selected_name
    mov byte ptr [di],92
    inc di
    dec cx
    jz fs_read_done
fs_selected_name:
    lea si,[bp-15]
fs_selected_loop:
    lodsb
    or al,al
    jz fs_selected_finish
    cmp al,32
    jbe fs_read_done
    cmp al,92
    je fs_read_done
    cmp al,47
    je fs_read_done
    cmp al,58
    je fs_read_done
    cmp al,42
    je fs_read_done
    cmp al,63
    je fs_read_done
    mov byte ptr [di],al
    inc di
    loop fs_selected_loop
    ; Exactly 66 characters may fit, provided the next byte is NUL.
    cmp byte ptr [si],0
    jne fs_read_done
fs_selected_finish:
    mov byte ptr [di],0
    lea si,[bp-92]
fs_read_copy:
    mov di,word ptr [bp-18]
    mov cx,word ptr [bp-20]
    dec cx
    jcxz fs_read_zero
fs_read_loop:
    lodsb
    mov byte ptr [di],al
    inc di
    or al,al
    jz fs_read_done
    loop fs_read_loop
fs_read_zero:
    mov byte ptr [di],0
fs_read_done:
    mov sp,bp
    pop bp
    ret
fs_send_zero:
    push word ptr [bx]
    push dx
    push ax
    xor ax,ax
    push ax
    push ax
fs_send:
    @CALL USER 111
    push ss
    pop ds
    ret
; Drive changes native selection, not DOS CWD. Invalid/unavailable ignored.
fs_drive_write:
    mov si,ax
    lodsb
    and al,223
    cmp al,65
    jb fs_drive_done
    cmp al,90
    ja fs_drive_done
    cmp word ptr [si],58
    jne fs_drive_done
    add al,32
    push bp
    mov bp,sp
    sub sp,6
    mov word ptr [bp-6],11611
    mov byte ptr [bp-4],al
    mov word ptr [bp-3],23853
    mov byte ptr [bp-1],0
    push word ptr [bx]
    @PUSH 1037 ; LB_SELECTSTRING
    @PUSH 65535
    push ss
    mov ax,bp
    sub ax,6
    push ax
    @CALL USER 111
    push ss
    pop ds
    mov sp,bp
    pop bp
fs_drive_done:
    ret
; Pattern 1..12 bytes, no whitespace or path separators. Validate before
; touching the persistent 13-byte buffer. Then enumerate just this list.
fs_pattern_write:
    mov si,ax
    xor cx,cx
fs_pattern_scan:
    lodsb
    or al,al
    jz fs_pattern_end
    cmp al,32
    jbe fs_pattern_done
    cmp al,92
    je fs_pattern_done
    cmp al,47
    je fs_pattern_done
    cmp al,58
    je fs_pattern_done
    cmp al,34
    je fs_pattern_done
    inc cx
    cmp cx,12
    jbe fs_pattern_scan
    ret
fs_pattern_end:
    jcxz fs_pattern_done
    mov dx,word ptr [bx+6]
    mov di,dx
    sub si,cx
    dec si
    inc cx
    push es
    push ds
    pop es
    rep movsb
    pop es
    mov ax,bx
    sub ax,FCHILD
    push dx
    xor dx,dx
    mov cx,18
    div cx
    pop dx
    mov cx,ax
    inc cx
    mov bx,word ptr [FHWND]
    xor si,si
    xor ax,ax
nb_fsm_patch:
    @JMPPATCH
fs_pattern_done:
    ret
