; Demand-linked DOS 2 file utilities. BX=FIO state; CX=12/13 Dir$
; (AX=pattern, DX=private 44-byte DTA, SI=13-byte result), 14 FileCopy
; (AX=source path, DX=destination path). FileCopy never overwrites.
start:
    mov di,bx
    mov word ptr [di+2],0
    cmp cx,14
    jne not_copy
    jmp copy_file
not_copy:
    jb dir_mode
    jmp manage_file
dir_mode:
    push bp
    mov bp,sp
    push es
    push si ; result
    push dx ; DTA
    mov byte ptr [si],0
    mov si,dx
    cmp cx,12
    je dir_first
    cmp byte ptr [si+43],0
    je dir_exit
    jmp dir_switch
 dir_first:
    mov byte ptr [si+43],0
 dir_switch:
    push ax
    push cx
    mov ah,47 ; DOS get DTA 2Fh, ES:BX
    int 33
    push es
    push bx
    mov dx,si
    mov ah,26 ; set DTA
    int 33
    mov cx,word ptr [bp-10]
    mov dx,word ptr [bp-8]
    cmp cx,12
    jne dir_next
    xor cx,cx
    mov ah,78
    jmp dir_search
 dir_next:
    mov ah,79
 dir_search:
    int 33
    pushf
    push ax
    ; Restore original DTA even on search error. AX/flags saved.
    push ds
    mov bx,word ptr [bp-14]
    mov dx,bx
    push word ptr [bp-12]
    pop ds
    mov ah,26
    int 33
    pop ds
    pop ax
    popf
    mov si,word ptr [bp-6]
    jc dir_fail
    mov byte ptr [si+43],1
    add si,30
    mov di,word ptr [bp-4]
    push ds
    pop es
    mov cx,13
    cld
    rep movsb
    jmp dir_exit
 dir_fail:
    mov byte ptr [si+43],0
    cmp ax,18
    je dir_exit
    cmp ax,2
    je dir_exit
    mov word ptr [di+2],ax
 dir_exit:
    push word ptr [bp-2]
    pop es
    mov sp,bp
    pop bp
    ret
 copy_file:
    push bp
    mov bp,sp
    push di ; state -2
    push dx ; dest path -4
    push ax ; src path -6
    xor ax,ax
    push ax ; error -8
    push ax ; dest handle -10 (0 not created)
    push ax ; source handle -12
    sub sp,512
    mov si,word ptr [bp-4]
    call copy_path
    jc copy_invalid
    mov si,word ptr [bp-6]
    call copy_path
    jc copy_invalid
    mov dx,word ptr [bp-4]
    mov ax,17152 ; destination attrs, must not exist
    int 33
    jc copy_probe_error
    mov ax,80
    jmp copy_error
 copy_probe_error:
    cmp ax,2
    jne copy_error
    mov dx,word ptr [bp-6]
    mov ax,15616
    int 33
    jc copy_error
    inc ax
    mov word ptr [bp-12],ax
    mov dx,word ptr [bp-4]
    xor cx,cx
    mov ax,15360
    int 33
    jc copy_error
    inc ax
    mov word ptr [bp-10],ax
 copy_loop:
    mov bx,word ptr [bp-12]
    dec bx
    mov dx,sp
    mov cx,512
    mov ah,63
    int 33
    jc copy_error
    or ax,ax
    jz copy_finish
    mov bx,word ptr [bp-10]
    dec bx
    mov cx,ax
    mov ah,64
    int 33
    jc copy_error
    cmp ax,cx
    je copy_loop
    mov ax,112
    jmp copy_error
 copy_invalid:
    mov ax,87
 copy_error:
    mov word ptr [bp-8],ax
 copy_finish:
    mov bx,word ptr [bp-12]
    or bx,bx
    jz copy_dest_close
    dec bx
    call copy_close
 copy_dest_close:
    mov bx,word ptr [bp-10]
    or bx,bx
    jz copy_result
    dec bx
    call copy_close
    jc copy_result ; cannot safely remove an unclosed destination
    cmp word ptr [bp-8],0
    je copy_result
    mov dx,word ptr [bp-4]
    mov ah,65
    int 33 ; remove incomplete destination, preserve original error
 copy_result:
    mov di,word ptr [bp-2]
    mov ax,word ptr [bp-8]
    mov word ptr [di+2],ax
    or ax,ax
    mov ax,0
    jnz copy_exit
    inc ax
 copy_exit:
    mov sp,bp
    pop bp
    ret
 copy_close:
    mov ah,62
    int 33
    jnc copy_close_done
    cmp word ptr [bp-8],0
    jne copy_close_failed
    mov word ptr [bp-8],ax
 copy_close_failed:
    stc
 copy_close_done:
    ret
 copy_path:
    cmp byte ptr [si],0
    je copy_path_bad
    cld
    mov cx,127
 copy_path_next:
    lodsb
    cmp al,42
    je copy_path_bad
    cmp al,63
    je copy_path_bad
    or al,al
    jz copy_path_ok
    loop copy_path_next
    jmp copy_path_bad
 copy_path_ok:
    clc
    ret
 copy_path_bad:
    stc
    ret

; 15 FileKill (AX=path); 16 FileRename (AX=source, DX=destination).
; FileCopy convention: 1=success, 0=failure; DOS error in shared record.
manage_file:
    push ax
    push dx
    push cx
    mov si,ax
    call copy_path
    pop cx
    pop dx
    pop ax
    jc manage_invalid
    cmp cx,15
    je manage_delete
    push ax
    push dx
    mov si,dx
    call copy_path
    pop di
    pop dx
    jc manage_invalid
    push es
    push ds
    pop es
    mov ah,86
    push bx
    int 33
    pop bx
    pop es
    jmp manage_result
manage_delete:
    mov dx,ax
    mov ah,65
    push bx
    int 33
    pop bx
manage_result:
    jc manage_error
    mov ax,1
    ret
manage_invalid:
    mov ax,87
manage_error:
    mov word ptr [bx+2],ax
    xor ax,ax
    ret
