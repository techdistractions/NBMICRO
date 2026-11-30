; Optional activation snapshot runtime. BX = code-segment table:
; state offset, backup byte count including link, empty-string pointer,
; then pairs (data offset, byte length; zero length = owned descriptor),
; terminated by a zero offset. First call does not allocate a backup.
; Nested entry saves live scratch only, never globals or runtime state.
start:
    @MARK 1
    push bp
    mov bp,sp
    push bx
    push si
    push di
    push es
    mov si,bx
    mov bx,word ptr cs:[si]
    cmp word ptr [bx],0
    jne temp_nested
    mov word ptr [bx],1
    jmp temp_reset
 temp_nested:
    mov cx,word ptr cs:[si+2]
    mov dx,8
    call temp_heap
    or ax,ax
    jz temp_enter_done
    mov di,ax
    mov bx,word ptr cs:[si]
    mov ax,word ptr [bx]
    mov word ptr [bx],di
    mov word ptr [di],ax
    add di,2
    push ds
    pop es
    cld
    add si,6
 temp_save_next:
    mov bx,si
    mov si,word ptr cs:[bx]
    or si,si
    jz temp_reset
    mov cx,word ptr cs:[bx+2]
    or cx,cx
    jnz temp_save_copy
    mov cx,4
 temp_save_copy:
    rep movsb
    mov si,bx
    add si,4
    jmp temp_save_next
 temp_reset:
    mov si,word ptr [bp-2]
    mov dx,word ptr cs:[si+4]
    add si,6
 temp_reset_next:
    mov bx,word ptr cs:[si]
    or bx,bx
    jz temp_enter_ok
    cmp word ptr cs:[si+2],0
    jne temp_reset_skip
    mov word ptr [bx],dx
    mov word ptr [bx+2],0
 temp_reset_skip:
    add si,4
    jmp temp_reset_next
 temp_enter_ok:
    mov ax,1
 temp_enter_done:
    pop es
    pop di
    pop si
    pop bx
    pop bp
    ret
; Leave a successfully entered activation. Release only owned temporary
; descriptors; restore the previous scratch and link on recursive return.
 temp_leave:
    push bp
    mov bp,sp
    push bx
    push si
    push di
    push es
    mov si,bx
    add si,6
 temp_free_next:
    mov bx,word ptr cs:[si]
    or bx,bx
    jz temp_restore
    cmp word ptr cs:[si+2],0
    jne temp_free_skip
    mov dx,11
    call temp_heap
    mov bx,word ptr cs:[si]
    mov word ptr [bx+2],0
 temp_free_skip:
    add si,4
    jmp temp_free_next
 temp_restore:
    mov si,word ptr [bp-2]
    mov bx,word ptr cs:[si]
    mov ax,word ptr [bx]
    cmp ax,1
    jne temp_restore_nested
    mov word ptr [bx],0
    jmp temp_leave_done
 temp_restore_nested:
    push ax
    mov di,ax
    mov ax,word ptr [di]
    mov word ptr [bx],ax
    add di,2
    mov bx,di
    mov di,si
    mov si,bx ; SI backup source, DI table cursor
    add di,6
    push ds
    pop es
    cld
 temp_restore_next:
    mov bx,di
    mov di,word ptr cs:[bx]
    or di,di
    jz temp_restore_done
    mov cx,word ptr cs:[bx+2]
    or cx,cx
    jnz temp_restore_copy
    mov cx,4
 temp_restore_copy:
    rep movsb
    mov di,bx
    add di,4
    jmp temp_restore_next
 temp_restore_done:
    pop ax
    mov dx,9
    call temp_heap
 temp_leave_done:
    pop es
    pop di
    pop si
    pop bx
    pop bp
    ret
 temp_heap:
    @JMPPATCH
