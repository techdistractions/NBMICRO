; Demand-linked Win16 launcher, adapted from NOWBAT WAS.ASM.
; AX=wait flag, DX=command string offset, BX=ShellError storage.
; Win16 LOADPARAMS (14 bytes), counted tail + NUL, show block (2,1).
; Work buffers live on the stack, not in EXE data. DS=SS in MICROWIN.
start:
    push bx
    push cx
    push dx
    push si
    push di
    push bp
    push es
    mov bp,sp
    sub sp,284
    mov word ptr [bp-284],ax
    mov word ptr [bp-282],bx
    mov si,dx
    lea di,[bp-128]
    push ss
    pop es
    cld
shell_skip:
    lodsb
    cmp al,32
    je shell_skip
    cmp al,9
    je shell_skip
    or al,al
    jz shell_invalid
    xor dx,dx
    cmp al,34
    jne shell_unquoted
    inc dx
    lodsb
shell_unquoted:
    mov cx,127
shell_path_loop:
    or al,al
    jz shell_path_end
    cmp al,34
    je shell_quote_end
    or dx,dx
    jnz shell_path_byte
    cmp al,32
    je shell_path_end
    cmp al,9
    je shell_path_end
shell_path_byte:
    or cx,cx
    jz shell_invalid
    stosb
    dec cx
    lodsb
    jmp shell_path_loop
shell_quote_end:
    or dx,dx
    jz shell_invalid
    xor dx,dx
    lodsb
    cmp al,32
    je shell_path_end
    cmp al,9
    je shell_path_end
    or al,al
    jnz shell_invalid
shell_path_end:
    or dx,dx
    jnz shell_invalid
    cmp cx,127
    je shell_invalid
    mov byte ptr es:[di],0
    lea di,[bp-257]
    xor cx,cx
    or al,al
    jz shell_tail_end
shell_tail_skip:
    lodsb
    cmp al,32
    je shell_tail_skip
    cmp al,9
    je shell_tail_skip
shell_tail_loop:
    or al,al
    jz shell_tail_end
    cmp cx,127
    jae shell_invalid
    stosb
    inc cx
    lodsb
    jmp shell_tail_loop
shell_tail_end:
    mov byte ptr es:[di],0
    mov byte ptr [bp-258],cl
    ; Probe path first: Win2 can show an unattended Change Disk dialog
    ; on a missing LoadModule target. No Windows search-path fallback.
    lea dx,[bp-128]
    mov ax,15616
    int 33
    jc shell_failure
    mov bx,ax
    mov ah,62
    int 33
    jc shell_failure
    ; Fill LOADPARAMS and SW_SHOWNORMAL, preserving 8086 instructions.
    xor ax,ax
    mov word ptr [bp-272],ax
    mov word ptr [bp-262],ax
    mov word ptr [bp-260],ax
    lea ax,[bp-258]
    mov word ptr [bp-270],ax
    mov ax,ss
    mov word ptr [bp-268],ax
    mov word ptr [bp-264],ax
    lea ax,[bp-276]
    mov word ptr [bp-266],ax
    mov word ptr [bp-276],2
    mov word ptr [bp-274],1
    push ss
    lea ax,[bp-128]
    push ax
    push ss
    lea ax,[bp-272]
    push ax
    @CALL KERNEL 45
    call shell_restore_segments
    cmp ax,32
    jb shell_failure
    cmp word ptr [bp-284],0
    je shell_success
    mov word ptr [bp-278],ax
    push ax
    @CALL KERNEL 48
    call shell_restore_segments
    or ax,ax
    jnz shell_baseline
    inc ax ; NOWBAT Win1 loader race fallback
shell_baseline:
    mov word ptr [bp-280],ax
shell_poll:
    push word ptr [bp-278]
    @CALL KERNEL 48
    call shell_restore_segments
    cmp ax,word ptr [bp-280]
    jb shell_success
    @CALL KERNEL 29
    call shell_restore_segments
    jmp shell_poll
shell_invalid:
    mov ax,87
shell_failure:
    or ax,ax
    jnz shell_return
    inc ax
    jmp shell_return
shell_success:
    xor ax,ax
shell_return:
    mov bx,word ptr [bp-282]
    mov word ptr [bx],ax
    mov sp,bp
    pop es
    pop bp
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    ret
shell_restore_segments:
    ; Win1 loader/scheduler may change both segment registers and DF.
    push ss
    pop ds
    push ss
    pop es
    cld
    ret
