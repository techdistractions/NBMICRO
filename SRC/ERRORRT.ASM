; BX = global state: ERR number, activation pointer, pending flag, message.
; Activation on stack (DS=SS): prev, mode, active, retry, next, SP, BP, exit.
start:
    @NEAR err_enter
    @NEAR err_mark
    @NEAR err_leave
    @NEAR err_raise
    @NEAR err_resume
    @NEAR err_check
    @NEAR err_file
    @NEAR err_mode
err_enter:
    pop dx
    push cx ; epilogue
    push bp
    xor ax,ax
    push ax
    push ax
    push ax
    push ax
    push ax
    push word ptr [bx+2]
    mov word ptr [bx+2],sp
    push dx
    ret
err_mark:
    pop si
    mov di,word ptr [bx+2]
    cmp word ptr [di+4],0
    jne err_mark_done
    mov ax,si
    sub ax,6
    mov word ptr [di+6],ax
    mov ax,word ptr cs:[si]
    mov word ptr [di+8],ax
    mov word ptr [di+10],sp
    mov word ptr [di+12],bp
err_mark_done:
    add si,2
    push si
    ret
err_leave:
    pop cx
    mov si,word ptr [bx+2]
    mov di,word ptr [si]
    mov word ptr [bx+2],di
    mov sp,si
    add sp,16
    push cx
    ret
err_mode:
    mov si,word ptr [bx+2]
    mov word ptr [si+2],dx
    ret
err_raise:
    cmp ax,1
    jb err_invalid
    cmp ax,99
    jbe err_store
err_invalid:
    mov ax,5
err_store:
    mov word ptr [bx],ax
    mov word ptr [bx+4],1
    jmp err_dispatch
err_check:
    pushf
    cmp word ptr [bx+4],0
    jne err_pending
    popf
    ret
err_pending:
    popf
    jmp err_dispatch
err_file:
    ; CX = channel error-word address. AX/DX and flags survive success.
    pushf
    push si
    mov si,cx
    cmp word ptr [si],0
    jne err_file_bad
    pop si
    popf
    ret
err_file_bad:
    mov ax,word ptr [si]
    pop si
    popf
    ; Map DOS/channel errors to BASIC runtime numbers.
    cmp ax,2
    jne err_path
    mov ax,53
    jmp err_store
err_path:
    cmp ax,3
    jne err_access
    mov ax,76
    jmp err_store
err_access:
    cmp ax,5
    jne err_handle
    mov ax,70
    jmp err_store
err_handle:
    cmp ax,6
    jne err_already
    mov ax,52
    jmp err_store
err_already:
    cmp ax,4
    jne err_diskfull
    mov ax,55
    jmp err_store
err_diskfull:
    cmp ax,112
    jne err_eof
    mov ax,61
    jmp err_store
err_eof:
    cmp ax,38
    jne err_exists
    mov ax,62
    jmp err_store
err_exists:
    cmp ax,80
    jne err_other
    mov ax,58
    jmp err_store
err_other:
    mov ax,57
    jmp err_store
err_dispatch:
    mov si,word ptr [bx+2]
    or si,si
    jz err_fatal
    cmp word ptr [si+4],0
    jne err_propagate
    mov ax,word ptr [si+2]
    or ax,ax
    jz err_propagate
    mov word ptr [bx+4],0
    cmp ax,1
    je err_auto
    mov word ptr [si+4],1
    jmp err_jump
err_auto:
    mov ax,word ptr [si+8]
err_jump:
    mov sp,word ptr [si+10]
    mov bp,word ptr [si+12]
    push ax
    ret
err_propagate:
    cmp word ptr [si],0
    je err_fatal
    ; Return normally through cleanup (including owned local strings).
    mov sp,si
    mov bp,word ptr [si+12]
    push word ptr [si+14]
    ret
err_resume:
    mov si,word ptr [bx+2]
    cmp word ptr [si+4],0
    je err_no_resume
    pop ax
    cmp dx,3
    je err_resume_target
    mov ax,word ptr [si+6]
    cmp dx,1
    je err_resume_target
    mov ax,word ptr [si+8]
err_resume_target:
    mov word ptr [bx],0
    mov word ptr [bx+4],0
    mov word ptr [si+4],0
    jmp err_jump
err_no_resume:
    mov ax,20
    jmp err_store
err_fatal:
    mov ax,word ptr [bx]
    lea di,[bx+20]
    xor dx,dx
    mov cx,10
    div cx
    add al,48
    add dl,48
    mov byte ptr [di],al
    mov byte ptr [di+1],dl
    xor ax,ax
    push ax
    push ds
    lea ax,[bx+6]
    push ax
    push ds
    push ax
    xor ax,ax
    push ax
nb_patch_error:
    @CALL USER 1
    mov ax,19457
    int 33
