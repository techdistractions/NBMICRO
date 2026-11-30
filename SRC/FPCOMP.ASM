; Install one copy of the software arithmetic core on first use.
; AX = absolute host entry; SI/BX/CX/DX preserved, DI advances.
fp_call:
    push bx
    push cx
    push dx
    push si
    push ax
    call fp_install
    call emit_op_232
    pop ax
    sub ax,offset fp_start
    add ax,word ptr [FPBASE]
    sub ax,di
    sub ax,2
    call emit_word
    pop si
    pop dx
    pop cx
    pop bx
    ret
fp_install:
    cmp word ptr [FPBASE],0
    jne fp_installed
    push bx
    push cx
    push dx
    push si
    call emit_jump
    push bx
    mov word ptr [FPBASE],di
    mov si,offset fp_start
    mov cx,offset fp_end
    sub cx,si
fp_copy_loop:
    mov al,byte ptr cs:[si]
    inc si
    call emit_byte
    loop fp_copy_loop
    pop bx
    call patch_relative
    pop si
    pop dx
    pop cx
    pop bx
fp_installed:
    ret
to_single:
    cmp word ptr [NUMWIDE],2
    je to_single_done
    call widen_ax
    mov ax,offset fp_i2f
    call fp_call
    mov word ptr [NUMWIDE],2
to_single_done:
    ret
num_pop_single:
    push ax
    call to_single
    mov al,91
    call emit_byte
    pop ax
    push ax
    or ax,ax
    jnz num_single_wide_left
    call num_pop_extend
    jmp num_single_convert_left
num_single_wide_left:
    mov al,89
    call emit_byte
num_single_convert_left:
    pop ax
    cmp ax,2
    je num_single_done
    ; Save RHS, convert lhs, put lhs back into CX:BX.
    mov ax,20562 ; PUSH DX; PUSH AX
    call emit_word
    mov ax,55433 ; MOV AX,BX
    call emit_word
    mov ax,51849 ; MOV DX,CX
    call emit_word
    mov ax,offset fp_i2f
    call fp_call
    mov ax,50057 ; MOV BX,AX
    call emit_word
    mov ax,53641 ; MOV CX,DX
    call emit_word
    mov ax,23128 ; POP AX; POP DX
    call emit_word
num_single_done:
    ret
fp_emit_binary:
    push ax
    call emit_op_190
    pop ax
    call emit_word
    mov ax,offset fp_binary
    jmp fp_call
real_literal:
    call fp_parse
    jc decimal_range
    mov bx,ax
    mov cx,dx
    ret
