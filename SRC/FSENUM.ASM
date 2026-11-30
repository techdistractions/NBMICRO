; Native directory enumeration. BX=parent, CX=list ID, SI=path label ID
; AX=DDL flags, DX=read-only DOS specification. Stack-local mutable copy.
; DlgDirList owns enumeration, sorting, and the directory/path label.
fs_enum:
    push bp
    mov bp,sp
    sub sp,128
    push si
    push di
    push ax
    push cx
    mov si,dx
    mov di,bp
    sub di,128
    mov cx,127
fs_enum_copy:
    lodsb
    mov byte ptr [di],al
    inc di
    or al,al
    jz fs_enum_ready
    loop fs_enum_copy
    mov byte ptr [di],0
fs_enum_ready:
    pop cx
    pop ax
    pop di
    pop si
    push bx
    push ss
    mov dx,bp
    sub dx,128
    push dx
    push cx
    push si
    push ax
    @CALL USER 100
    push ss
    pop ds
    mov sp,bp
    pop bp
    ret
