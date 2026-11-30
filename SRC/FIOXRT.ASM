; Optional DOS2-compatible file management. BX=shared FIO state.
; AX=9 create new, 10 rename, 11 delete. DX=path, CX=rename destination.
; Reject wildcard and empty paths; no directory enumeration side effects.
start:
    mov word ptr [bx+2],0
    cmp word ptr [bx],0
    jne channel_open
    cld
    push ax
    mov si,dx
    call validate_path
    pop ax
    jc invalid_path
    cmp ax,9
    je new_file
    cmp ax,10
    je rename_file
    mov ah,65 ; 41h delete one file
    jmp file_op
rename_file:
    mov si,cx
    call validate_path
    jc invalid_path
    push es
    push ds
    pop es
    mov di,cx
    mov ah,86 ; 56h rename; DOS refuses existing destination
    push bx
    int 33
    pop bx
    pop es
    jmp file_result
new_file:
    ; DOS2 has no exclusive-create syscall. Attribute probe distinguishes
    ; not-found from access denied. No yield between probe and create.
    mov ax,17152 ; 4300h attributes
    push bx
    int 33
    pop bx
    jnc exists_error
    cmp ax,2
    jne file_error
    xor cx,cx
    mov ax,15360 ; 3C00h create
    push bx
    int 33
    pop bx
    jc file_error
    inc ax
    mov word ptr [bx],ax
    ret
file_op:
    push bx
    int 33
    pop bx
file_result:
    jc file_error
    ret
exists_error:
    mov ax,80
    jmp file_error
channel_open:
    mov ax,4
    jmp file_error
invalid_path:
    mov ax,87
file_error:
    mov word ptr [bx+2],ax
    ret
validate_path:
    cmp byte ptr [si],0
    je path_bad
path_next:
    lodsb
    cmp al,42
    je path_bad
    cmp al,63
    je path_bad
    or al,al
    jnz path_next
    clc
    ret
path_bad:
    stc
    ret
