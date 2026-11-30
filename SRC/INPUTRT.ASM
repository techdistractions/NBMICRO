; Optional native InputBox. BX=state (prompt pointer + 128-byte answer),
; AX=prompt, DX=owner. Both code and data are in the existing NE segments.
start:
    mov word ptr [bx],ax
    mov byte ptr [bx+2],0
    push bx
    push dx
    push cs
nb_patch_input:
    mov ax,22136 ; patched callback code offset
    push ax
    push word ptr [APPINST]
    @CALL KERNEL 51
    push ss
    pop ds
    pop bx ; owner
    mov cx,ax
    or ax,dx
    jz input_failed
    push dx
    push cx
    push word ptr [APPINST]
    @PUSH 0
    @PUSH 2
    push bx
    push dx
    push cx
    @CALL USER 87
    push ss
    pop ds
    push ax
    ; FreeProcInstance needs the saved pointer, not the modal result.
    pop bx
    pop ax
    pop dx
    push bx
    push dx
    push ax
    @CALL KERNEL 52
    push ss
    pop ds
    pop ax
    pop bx
    cmp ax,1
    je input_done
    mov byte ptr [bx+2],0
input_done:
    ret
input_failed:
    pop bx
    ret
; Far Pascal callback (HWND,message,wParam,lParam).
input_proc:
    push bp
    mov bp,sp
    push ds
    push bx
    push si
    push di
    push ss
    pop ds
nb_patch_state:
    mov bx,4660 ; patched state offset
    cmp word ptr [bp+12],272
    je input_init
    cmp word ptr [bp+12],273
    jne input_unhandled
    cmp word ptr [bp+10],1
    je input_ok
    cmp word ptr [bp+10],2
    jne input_unhandled
    xor ax,ax
    jmp input_end
input_init:
    push word ptr [bp+14]
    @PUSH 201
    push ds
    push word ptr [bx]
    @CALL USER 92
    push ss
    pop ds
    jmp input_handled
input_ok:
    push word ptr [bp+14]
    @PUSH 200
    push ds
    add bx,2
    push bx
    @PUSH 128
    @CALL USER 93
    push ss
    pop ds
    mov ax,1
input_end:
    push word ptr [bp+14]
    push ax
    @CALL USER 88
    push ss
    pop ds
input_handled:
    mov ax,1
    jmp input_return
input_unhandled:
    xor ax,ax
input_return:
    pop di
    pop si
    pop bx
    pop ds
    pop bp
    retf 10
