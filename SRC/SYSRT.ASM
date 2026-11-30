; Optional native system inquiries. AX selector: 0 WINVER, 1 width,
; 2 height, 3 depth, 4 largest possible free global block (DWORD).
; Caller uses AX or DX:AX, never needs a hardware coprocessor.
start:
    push ds
    push es
    cmp ax,4
    je sys_mem
    or ax,ax
    jz sys_version
    push si
    push di
    mov si,ax
    @PUSH 0
    @CALL USER 66
    or ax,ax
    jz sys_screen_done
    mov di,ax
    cmp si,3
    je sys_depth
    shl si,1
    add si,6
    push di
    push si
    @CALL GDI 80
    jmp sys_release
sys_depth:
    push di
    @PUSH 12
    @CALL GDI 80
    push ax
    push di
    @PUSH 14
    @CALL GDI 80
    pop cx
    mul cx
sys_release:
    push ax
    @PUSH 0
    push di
    @CALL USER 68
    pop ax
sys_screen_done:
    pop di
    pop si
    jmp sys_done
sys_version:
    @CALL KERNEL 3
    mov bl,ah
    xor bh,bh
    xor ah,ah
    mov cx,100
    mul cx
    add ax,bx
    jmp sys_done
sys_mem:
    @PUSH 0
    push ax
    @CALL KERNEL 25
sys_done:
    pop es
    pop ds
