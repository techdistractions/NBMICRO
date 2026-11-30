; Dynamic text file input. AX=empty string pointer, BX=destination
; descriptor, CX=existing file channel state, DL=6 line / 7 counted INPUT$; SI=requested count for mode 7.
; Allocate incrementally from the shared heap; retain original string on
; failure. A full buffer is probed before growing, so exact EOF is cheap.
start:
    push bp
    mov bp,sp
    push bx
    push cx
    push dx
    push si
    push di
    push es
    push ax ; BP-14 empty
    xor ax,ax
    push ax ; BP-16 scratch pointer
    push ax ; BP-18 length
    push ax ; BP-20 capacity (incl NUL)
    mov di,word ptr [bp-4]
    mov word ptr [di+2],0
    cmp word ptr [di],0
    jne dyn_file_next
    mov ax,6
    jmp dyn_file_error
dyn_file_next:
    mov di,word ptr [bp-4]
    mov bx,word ptr [di]
    dec bx
    cmp byte ptr [bp-6],7
    jne dyn_file_byte
    mov ax,word ptr [bp-8] ; saved count, signed INTEGER
    or ax,ax
    jle dyn_file_finish
    sub ax,word ptr [bp-18]
    jbe dyn_file_finish
    mov cx,word ptr [bp-20]
    sub cx,word ptr [bp-18]
    cmp cx,1
    jbe dyn_file_byte
    dec cx
    cmp cx,ax
    jbe dyn_file_count_ready
    mov cx,ax
dyn_file_count_ready:
    mov dx,word ptr [bp-16]
    add dx,word ptr [bp-18]
    mov si,dx
    mov ah,63
    int 33
    jc dyn_file_error
    or ax,ax
    jz dyn_file_finish
    add word ptr [bp-18],ax
    mov cx,ax
dyn_file_scan:
    cmp byte ptr [si],0
    je dyn_file_binary
    inc si
    loop dyn_file_scan
    jmp dyn_file_next
dyn_file_byte:
    mov dx,di
    add dx,6
    mov cx,1
    mov ah,63
    int 33
    jc dyn_file_error
    or ax,ax
    jz dyn_file_finish
    mov al,byte ptr [di+6]
    or al,al
    jz dyn_file_binary
    cmp byte ptr [bp-6],6
    jne dyn_file_space
    cmp al,10
    je dyn_file_finish
    cmp al,13
    je dyn_file_next
dyn_file_space:
    mov cx,word ptr [bp-20]
    sub cx,word ptr [bp-18]
    cmp cx,1
    ja dyn_file_append
    cmp word ptr [bp-18],32767
    jae dyn_file_big
    mov cx,word ptr [bp-20]
    or cx,cx
    jnz dyn_file_double
    mov cx,128
    jmp dyn_file_allocate
dyn_file_double:
    shl cx,1
    cmp cx,32768
    jbe dyn_file_allocate
    mov cx,32768
dyn_file_allocate:
    push cx
    call file_alloc
    pop cx
    or ax,ax
    jnz dyn_file_grown
    ; Retry only the actual minimum if geometric growth is unaffordable.
    mov cx,word ptr [bp-18]
    add cx,2
    push cx
    call file_alloc
    pop cx
    or ax,ax
    jz dyn_file_nomem
dyn_file_grown:
    push ax
    mov word ptr [bp-20],cx
    mov di,ax
    mov si,word ptr [bp-16]
    mov cx,word ptr [bp-18]
    push ds
    pop es
    cld
    rep movsb
    mov ax,word ptr [bp-16]
    or ax,ax
    jz dyn_file_new
    call file_free_ax
dyn_file_new:
    pop ax
    mov word ptr [bp-16],ax
dyn_file_append:
    mov di,word ptr [bp-4]
    mov al,byte ptr [di+6]
    mov bx,word ptr [bp-16]
    add bx,word ptr [bp-18]
    mov byte ptr [bx],al
    inc word ptr [bp-18]
    jmp dyn_file_next
dyn_file_finish:
    call file_free_desc
    mov ax,word ptr [bp-16]
    mov cx,word ptr [bp-18]
    or ax,ax
    jz dyn_file_empty
    mov si,ax
    add si,cx
    mov byte ptr [si],0
    inc cx
    jmp dyn_file_store
dyn_file_empty:
    mov ax,word ptr [bp-14]
dyn_file_store:
    mov word ptr [bx],ax
    mov word ptr [bx+2],cx
    jmp dyn_file_exit
dyn_file_big:
    mov ax,122
    jmp dyn_file_error
dyn_file_binary:
    mov ax,13
    jmp dyn_file_error
dyn_file_nomem:
    mov ax,8
dyn_file_error:
    mov di,word ptr [bp-4]
    mov word ptr [di+2],ax
    mov ax,word ptr [bp-16]
    or ax,ax
    jz dyn_file_exit
    call file_free_ax
dyn_file_exit:
    add sp,8
    pop es
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop bp
    ret
; All heap operations route through the already linked dynamic core.
file_free_desc:
    mov bx,word ptr [bp-2]
    cmp word ptr [bx+2],0
    je file_free_done
    mov ax,word ptr [bx]
    or ax,ax
    jz file_free_done
    call file_free_ax
file_free_done:
    ret
file_alloc:
    mov dx,8
    jmp file_heap
file_free_ax:
    mov dx,9
file_heap:
    @JMPPATCH
