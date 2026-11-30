; NOWN16 COMMAND215: ES:BX command line from InitTask, counted or ASCIIZ.
; DI destination (128 bytes in DGROUP); preserve startup registers.
copy_command:
    push ax
    push bx
    push cx
    push si
    push di
    mov ax,es
    or ax,ax
    jz cmd_end
    or bx,bx
    jz cmd_end
    mov si,bx
    xor cx,cx
    mov cl,byte ptr es:[si]
    cmp cx,127
    ja cmd_ascii
    add bx,cx
    inc bx
    cmp byte ptr es:[bx],13
    jne cmd_ascii
    inc si
    jmp cmd_skip
cmd_ascii:
    mov cx,127
cmd_skip:
    jcxz cmd_end
    mov al,byte ptr es:[si]
    cmp al,32
    je cmd_advance
    cmp al,9
    jne cmd_copy
cmd_advance:
    inc si
    dec cx
    jmp cmd_skip
cmd_copy:
    jcxz cmd_end
    mov al,byte ptr es:[si]
    or al,al
    jz cmd_end
    cmp al,13
    je cmd_end
    mov byte ptr [di],al
    inc di
    inc si
    loop cmd_copy
cmd_end:
    mov byte ptr [di],0
    pop di
    pop si
    pop cx
    pop bx
    pop ax
    ret
