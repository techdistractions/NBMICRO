; BX native descriptor, AX temporary string descriptor, CX empty sentinel.
; List indexed entry additionally receives DX = zero-based index.
start:
    push si
    xor si,si
    jmp gui_common
gui_list_entry:
    push si
    mov si,1
    jmp gui_common
gui_selected_entry:
    push si
    mov si,2
gui_common:
    push bp
    mov bp,sp
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    push es
    or si,si
    jnz gui_list_length
    push word ptr [bx]
    @CALL USER GetWindowTextLength
    push ss
    pop ds
    jmp gui_length
gui_list_length:
    cmp si,2
    jne gui_list_index
    mov word ptr [bp-8],0
    mov dx,1033 ; LB_GETCURSEL
    call gui_list_query
    mov word ptr [bp-8],ax
gui_list_index:
    cmp word ptr [bp-8],0
    jl gui_empty
    mov dx,1035 ; LB_GETTEXTLEN
    call gui_list_query
gui_length:
    cmp ax,32766
    ja gui_empty
    inc ax
    mov cx,ax
    mov dx,8
    call gui_heap
    or ax,ax
    jz gui_empty
    push cx
    push ax
    mov di,ax
    mov byte ptr [di],0
    mov bx,word ptr [bp-4]
    push word ptr [bx]
    cmp word ptr [bp-10],0
    jne gui_list_text
    push ds
    push ax
    push cx
    @CALL USER GetWindowText
    jmp gui_text_done
gui_list_text:
    @PUSH 1034 ; LB_GETTEXT
    push word ptr [bp-8]
    push ds
    push di
    @CALL USER 111
gui_text_done:
    push ss
    pop ds
    pop ax
    pop cx
    jmp gui_commit
gui_empty:
    mov ax,word ptr [bp-6]
    xor cx,cx
gui_commit:
    mov bx,word ptr [bp-2]
    mov dx,12
    call gui_heap
    pop es
    pop di
    mov sp,bp
    pop bp
    pop si
    ret
gui_list_query:
    mov bx,word ptr [bp-4]
    push word ptr [bx]
    push dx
    push word ptr [bp-8]
    @PUSH 0
    @PUSH 0
    @CALL USER 111
    push ss
    pop ds
    ret
gui_heap:
    @JMPPATCH
