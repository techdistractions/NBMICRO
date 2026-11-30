; Demand-emitted LONG helpers, 8086 only. LHS CX:BX, RHS DX:AX.
start:
    @MARK 1
    ; low 32 bits of the unsigned product are also the signed product.
    mov si,dx
    mov di,ax
    mul cx
    mov cx,ax
    mov ax,si
    mul bx
    add cx,ax
    mov ax,di
    mul bx
    add dx,cx
    @MARK 2
    ; signed division: quotient DX:AX, remainder CX:BX. Zero divisor -> 0.
    mov si,ax
    or si,dx
    jnz ldiv_nonzero
    xor ax,ax
    xor dx,dx
    xor bx,bx
    xor cx,cx
    jmp ldiv_end
ldiv_nonzero:
    push bp
    mov si,cx
    push si ; dividend sign for remainder
    xor si,dx
    push si ; quotient sign
    or cx,cx
    jns ldiv_abs_rhs
    neg cx
    neg bx
    sbb cx,0
ldiv_abs_rhs:
    or dx,dx
    jns ldiv_init
    neg dx
    neg ax
    sbb dx,0
ldiv_init:
    xor si,si
    xor di,di
    mov bp,32
ldiv_loop:
    shl bx,1
    rcl cx,1
    rcl di,1
    rcl si,1
    cmp si,dx
    jb ldiv_next
    ja ldiv_sub
    cmp di,ax
    jb ldiv_next
ldiv_sub:
    sub di,ax
    sbb si,dx
    inc bx
ldiv_next:
    dec bp
    jnz ldiv_loop
    mov ax,bx
    mov dx,cx
    mov bx,di
    mov cx,si
    pop si
    or si,si
    jns ldiv_rem_sign
    neg dx
    neg ax
    sbb dx,0
ldiv_rem_sign:
    pop si
    or si,si
    jns ldiv_return
    neg cx
    neg bx
    sbb cx,0
ldiv_return:
    pop bp
ldiv_end:
    @MARK 3
    ; Signed comparison with an unsigned low word. Return -1 / 0 / +1.
    cmp cx,dx
    jl lcmp_less
    jg lcmp_more
    cmp bx,ax
    jb lcmp_less
    ja lcmp_more
    xor ax,ax
    jmp lcmp_end
lcmp_less:
    mov ax,65535
    jmp lcmp_end
lcmp_more:
    mov ax,1
lcmp_end:
    @MARK 4
    ; DX:AX to signed decimal at DI. Unsigned magnitude div by 10,
    ; dividing the high word first so no 8086 DIV overflow occurs.
    or dx,dx
    jns lstr_init
    mov byte ptr [di],45
    inc di
    neg dx
    neg ax
    sbb dx,0
lstr_init:
    mov bx,10
    xor cx,cx
lstr_digit:
    mov si,ax
    mov ax,dx
    xor dx,dx
    div bx
    push ax
    mov ax,si
    div bx
    mov si,dx
    pop dx
    push si
    inc cx
    mov si,ax
    or si,dx
    jnz lstr_digit
lstr_pop:
    pop ax
    add al,48
    mov byte ptr [di],al
    inc di
    loop lstr_pop
    mov byte ptr [di],0
    @MARK 5
