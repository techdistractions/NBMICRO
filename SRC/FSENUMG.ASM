; Guest filesystem enumeration with private absolute directory per list.
; ABI as FSENUM. Spec is 13 bytes, DDL flags word, 68-byte path for
; directory/file lists. Drive lists use original native enumeration.
start:
    xor di,di
    jmp fs_guest
; Runtime Path setter: AX=source, BX=child descriptor.
fs_path_write:
    mov si,ax
    mov dx,word ptr [bx+6]
    mov di,si
    mov ax,bx
    sub ax,FCHILD
    push dx
    xor dx,dx
    mov cx,18
    div cx
    pop dx
    mov cx,ax
    inc cx
    mov bx,word ptr [FHWND]
    mov si,dx
    mov ax,word ptr [si+13]
fs_guest:
    cmp ax,49152
    jne fs_guest_path
    xor si,si
    jmp fs_enum
fs_guest_path:
    push bp
    mov bp,sp
    sub sp,152
    mov word ptr [bp-2],bx
    mov word ptr [bp-4],cx
    mov word ptr [bp-6],ax
    mov word ptr [bp-8],dx
    mov si,dx
    add si,15
    or di,di
    jz fs_existing
    mov si,di
fs_existing:
    mov word ptr [bp-10],si
    mov ah,25 ; DOS current drive, zero-based
    int 33
    xor ah,ah
    mov word ptr [bp-12],ax
    mov si,word ptr [bp-10]
    cmp byte ptr [si],0
    jne fs_validate
    or di,di ; explicit empty assignment is invalid
    jnz fs_guest_done
    inc ax
    jmp fs_target
fs_validate:
    lodsb
    and al,223
    cmp al,65
    jb fs_guest_done
    cmp al,90
    ja fs_guest_done
    cmp word ptr [si],23610 ; ':\'
    jne fs_guest_done
    sub al,64
    xor ah,ah
    push ax
    add si,2
    mov cx,64 ; up to 63 chars after root, then NUL
fs_validate_next:
    lodsb
    or al,al
    jz fs_validate_ok
    cmp al,32
    jbe fs_validate_bad
    cmp al,34
    je fs_validate_bad
    cmp al,42
    je fs_validate_bad
    cmp al,63
    je fs_validate_bad
    cmp al,47
    je fs_validate_bad
    cmp al,58
    je fs_validate_bad
    loop fs_validate_next
fs_validate_bad:
    pop ax
    jmp fs_guest_done
fs_validate_ok:
    pop ax
fs_target:
    mov word ptr [bp-14],ax ; 1-based target drive
    mov dx,ax
    lea si,[bp-84]
    call fs_get_path
    jc fs_guest_done
    mov dx,word ptr [bp-10]
    mov si,dx
    cmp byte ptr [si],0
    jne fs_change
    lea dx,[bp-84]
fs_change:
    mov ah,59 ; DOS CHDIR absolute, does not select drive
    int 33
    jc fs_guest_done
    mov dx,word ptr [bp-14]
    lea si,[bp-152]
    call fs_get_path
    jc fs_restore
    mov dx,word ptr [bp-14]
    dec dx
    mov ah,14 ; select target drive only for native enumeration
    int 33
    mov bx,word ptr [bp-2]
    mov cx,word ptr [bp-4]
    mov ax,word ptr [bp-6]
    mov dx,word ptr [bp-8]
    xor si,si
    call fs_enum
    or ax,ax
    jz fs_restore
    mov di,word ptr [bp-8]
    add di,15
    lea si,[bp-152]
    push es
    push ds
    pop es
fs_path_copy:
    lodsb
    stosb
    or al,al
    jnz fs_path_copy
    pop es
fs_restore:
    lea dx,[bp-84]
    mov ah,59
    int 33
    mov dx,word ptr [bp-12]
    mov ah,14
    int 33
fs_guest_done:
    mov sp,bp
    pop bp
    ret
; DL=1-based drive, DS:SI=68-byte path buffer. DOS 47 returns a
; directory without drive or leading slash, at most 63 bytes + NUL.
fs_get_path:
    mov ax,dx
    add al,64
    mov byte ptr [si],al
    mov word ptr [si+1],23610
    add si,3
    mov ah,71
    int 33
    ret
@INCLUDE FSENUM
