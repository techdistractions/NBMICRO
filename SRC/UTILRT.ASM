; Small optional intrinsics. Fragments are linked only on demand.
start:
    @MARK 1
    or ax,ax
    jns abs_word_done
    neg ax
abs_word_done:
    @MARK 2
    or dx,dx
    jns abs_long_done
    neg dx
    neg ax
    sbb dx,0
abs_long_done:
    @MARK 3
    and dx,32767
    @MARK 4
    or ax,ax
    jz sign_word_done
    js sign_word_negative
    mov ax,1
    jmp sign_word_done
sign_word_negative:
    mov ax,65535
sign_word_done:
    @MARK 5
    mov bx,dx
    or ax,dx
    jz sign_long_done
    or bx,bx
    js sign_long_negative
    mov ax,1
    jmp sign_long_done
sign_long_negative:
    mov ax,65535
sign_long_done:
    @MARK 6
    mov bx,dx
    and bx,32767
    or bx,ax
    mov ax,0
    jz sign_single_done
    or dx,dx
    js sign_single_negative
    inc ax
    jmp sign_single_done
sign_single_negative:
    dec ax
sign_single_done:
    @MARK 7
    ; BX = random state; nonnegative 15-bit result. Shared LCG.
    mov ax,word ptr [bx]
    mov cx,25173
    mul cx
    add ax,13849
    mov word ptr [bx],ax
    and ax,32767
    @MARK 8
    ; Seed with DOS clock; no extra imports.
    mov ah,44
    int 33
    mov ax,cx
    xor ax,dx
    @MARK 9
    ; DI = output buffer, AX=0 date / 1 time.
    or ax,ax
    jnz util_time
    mov ah,42
    int 33
    push dx
    mov ax,cx
    xor dx,dx
    mov bx,100
    div bx
    push dx
    call util_two
    pop ax
    call util_two
    mov byte ptr [di],45
    inc di
    pop dx
    push dx
    mov al,dh
    call util_two
    mov byte ptr [di],45
    inc di
    pop dx
    mov al,dl
    call util_two
    jmp util_date_done
util_time:
    mov ah,44
    int 33
    push dx
    push cx
    mov al,ch
    call util_two
    mov byte ptr [di],58
    inc di
    pop cx
    mov al,cl
    call util_two
    mov byte ptr [di],58
    inc di
    pop dx
    mov al,dh
    call util_two
util_date_done:
    mov byte ptr [di],0
    jmp util_date_end
util_two:
    xor ah,ah
    xor dx,dx
    mov bx,10
    div bx
    mov ah,dl
    add ax,12336 ; add ASCII '0' to both quotient and remainder
    mov word ptr [di],ax
    add di,2
    ret
util_date_end:
    @MARK 10
