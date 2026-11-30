; Demand-emitted native string fragments. No interpreter or USER calls.
; NOWN16 NOWNSTR.INC signed leading-decimal VAL semantics, compacted for
; bounded NUL-terminated strings. DI = destination, SI = source, CX = capacity.
start:
    @MARK 1
copy_char:
    lodsb
    mov byte ptr [di],al
    or al,al
    jz copy_done
    inc di
    loop copy_char
    mov byte ptr [di],0
copy_done:
    @MARK 2
    ; AX signed integer, DI points to an eight-byte scratch string.
    ; Negative minimum works with unsigned magnitude division.
    or ax,ax
    jns str_positive
    mov byte ptr [di],45
    inc di
    neg ax
str_positive:
    mov bx,10
    xor cx,cx
str_digit:
    xor dx,dx
    div bx
    push dx
    inc cx
    or ax,ax
    jnz str_digit
str_pop:
    pop ax
    add al,48
    mov byte ptr [di],al
    inc di
    loop str_pop
    mov byte ptr [di],0
    @MARK 3
    ; SI = terminated text; skip leading spaces, accept optional sign,
    ; consume decimal prefix, wrap to a 16-bit result in AX.
    xor bx,bx
    xor di,di
val_space:
    lodsb
    cmp al,32
    je val_space
    cmp al,45
    jne val_plus
    inc di
    jmp val_next
val_plus:
    cmp al,43
    jne val_digit
val_next:
    lodsb
val_digit:
    sub al,48
    cmp al,9
    ja val_done
    xor ah,ah
    push ax
    mov ax,bx
    mov cx,10
    mul cx
    pop bx
    add bx,ax
    jmp val_next
val_done:
    mov ax,bx
    or di,di
    jz val_return
    neg ax
val_return:
    @MARK 4
    ; LEN: SI points at a bounded NUL-terminated string.
    xor ax,ax
len_loop:
    cmp byte ptr [si],0
    je len_done
    inc si
    inc ax
    jmp len_loop
len_done:
    @MARK 5
    ; INSTR: AX one-based start, SI text, DI needle. Case-sensitive.
    ; Return zero for invalid start or no match; empty needle matches at start
    ; if start is no greater than length + 1. No ES dependency.
    or ax,ax
    jz instr_miss
    js instr_miss
    mov bx,ax
instr_skip:
    dec ax
    jz instr_candidate
    cmp byte ptr [si],0
    je instr_miss
    inc si
    jmp instr_skip
instr_candidate:
    push si
    push di
instr_compare:
    mov al,byte ptr [di]
    or al,al
    jz instr_hit
    cmp al,byte ptr [si]
    jne instr_next
    inc si
    inc di
    jmp instr_compare
instr_next:
    pop di
    pop si
    cmp byte ptr [si],0
    je instr_miss
    inc si
    inc bx
    jmp instr_candidate
instr_hit:
    pop di
    pop si
    mov ax,bx
    jmp instr_done
instr_miss:
    xor ax,ax
instr_done:
    @MARK 6
    ; DX = NUL-terminated DOS path. No DTA or open handle changes.
    mov ax,17152 ; INT 21h AH=43h AL=0 (get attributes)
    int 33
    jc exists_false
    test cl,24 ; directory or volume label
    jnz exists_false
    mov ax,1
    jmp exists_done
exists_false:
    xor ax,ax
exists_done:
    @MARK 7
    ; CMPSTR: SI left, DI right, unsigned byte collation. AX -1/0/+1.
    xor bx,bx
cmpstr_next:
    lodsb
    cmp al,byte ptr [di]
    jne cmpstr_diff
    or al,al
    jz cmpstr_done
    inc di
    jmp cmpstr_next
cmpstr_diff:
    mov bx,1
    ja cmpstr_done
    neg bx
cmpstr_done:
    mov ax,bx
    @MARK 8
    ; SI source, DI destination, BX mode: 1 LTrim, 2 RTrim, 3 Trim,
    ; 4 UCase, 5 LCase, 6 Left, 7 Right, 8 Mid. AX count, DX start.
    cmp bx,6
    jb strop_transform
    or ax,ax
    jle strop_zero
    cmp bx,6
    je strop_copy_count
    cmp bx,7
    je strop_right
    ; MID: one-based start, skip at most the actual length.
    or dx,dx
    jle strop_zero
strop_mid_skip:
    dec dx
    jz strop_copy_count
    cmp byte ptr [si],0
    je strop_zero
    inc si
    jmp strop_mid_skip
strop_right:
    mov cx,si
strop_length:
    cmp byte ptr [si],0
    je strop_right_offset
    inc si
    jmp strop_length
strop_right_offset:
    mov dx,si
    sub dx,cx
    cmp dx,ax
    jbe strop_right_all
    sub si,ax
    jmp strop_copy_count
strop_right_all:
    mov si,cx
strop_copy_count:
    mov cx,ax
strop_copy:
    lodsb
    or al,al
    jz strop_zero
    mov byte ptr [di],al
    inc di
    loop strop_copy
strop_zero:
    mov byte ptr [di],0
    jmp strop_done
strop_transform:
    cmp bx,4
    jae strop_case
    test bl,1
    jz strop_trim_copy
strop_trim_skip:
    cmp byte ptr [si],32
    jne strop_trim_copy
    inc si
    jmp strop_trim_skip
strop_trim_copy:
    mov dx,di ; last non-space end position
strop_trim_next:
    lodsb
    or al,al
    jz strop_trim_end
    mov byte ptr [di],al
    inc di
    cmp al,32
    je strop_trim_next
    mov dx,di
    jmp strop_trim_next
strop_trim_end:
    test bl,2
    jz strop_zero
    mov di,dx
    jmp strop_zero
strop_case:
    lodsb
    or al,al
    jz strop_zero
    cmp bx,4
    jne strop_lower
    cmp al,97
    jb strop_case_copy
    cmp al,122
    ja strop_case_copy
    sub al,32
    jmp strop_case_copy
strop_lower:
    cmp al,65
    jb strop_case_copy
    cmp al,90
    ja strop_case_copy
    add al,32
strop_case_copy:
    mov byte ptr [di],al
    inc di
    jmp strop_case
strop_done:
    @MARK 9
