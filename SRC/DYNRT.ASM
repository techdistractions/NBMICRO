; Optional near-heap runtime. Windows owns the existing DGROUP local heap.
; Descriptor: fixed local allocation offset, element count (zero = absent).
; AX = upper bound, BX = descriptor, CX = element size, DX = flags
; (0 replace, 1 preserve, 2 erase). Failure leaves old allocation intact.
start:
    @MARK 1
    push bp
    mov bp,sp
    push bx
    push cx
    push dx
    push si
    push di
    push es
    cmp dl,10
    je dyn_clone
    cmp dl,11
    je dyn_release
    cmp dl,12
    je dyn_take
    cmp dl,8
    je dyn_direct_alloc
    cmp dl,9
    je dyn_direct_free
    cmp dl,3
    jae dyn_string
    cmp dl,2
    je dyn_erase
    or ax,ax
    js dyn_return
    cmp ax,32767
    je dyn_return
    inc ax
    push ax ; new count, BP-14
    mul cx
    or dx,dx
    jnz dyn_drop_count
    or ax,ax
    jz dyn_drop_count
    mov cx,ax
    call dyn_alloc
    or ax,ax
    jz dyn_drop_count
    push ax ; new near pointer, BP-16
    mov bx,word ptr [bp-2]
    cmp byte ptr [bp-6],0
    je dyn_release_old
    mov si,word ptr [bx]
    or si,si
    jz dyn_release_old
    mov cx,word ptr [bx+2]
    cmp cx,word ptr [bp-14]
    jbe dyn_copy_count
    mov cx,word ptr [bp-14]
dyn_copy_count:
    mov ax,cx
    mul word ptr [bp-4]
    mov cx,ax
    mov di,word ptr [bp-16]
    push ds
    pop es
    cld
    rep movsb
dyn_release_old:
    mov ax,word ptr [bp-14]
    call dyn_array_release
    call dyn_free
    pop ax
    pop cx
    mov word ptr [bx],ax
    mov word ptr [bx+2],cx
    jmp dyn_return
; Clone source into an independent BYVAL descriptor. AX=source, BX=empty
; sentinel. Return AX=owned pointer or sentinel, DX=size (zero on failure).
dyn_clone:
    mov si,ax
    call dyn_strlen
    inc cx
    push cx
    call dyn_alloc
    pop cx
    or ax,ax
    jz dyn_clone_fail
    mov word ptr [bp-6],cx
    push ax
    mov di,ax
    push ds
    pop es
    cld
    rep movsb
    pop ax
    jmp dyn_return
dyn_clone_fail:
    mov ax,word ptr [bp-2]
    mov word ptr [bp-6],0
    jmp dyn_return
dyn_release:
    call dyn_free
    jmp dyn_return
dyn_take:
    push ax
    call dyn_free
    pop ax
    mov word ptr [bx],ax
    mov cx,word ptr [bp-4]
    mov word ptr [bx+2],cx
    jmp dyn_return
dyn_direct_alloc:
    call dyn_alloc
    jmp dyn_return
dyn_direct_free:
    call dyn_free_ax
    jmp dyn_return
dyn_drop_count:
    pop ax
    jmp dyn_return
dyn_erase:
    xor ax,ax
    call dyn_array_release
    call dyn_free
    xor ax,ax
    mov word ptr [bx],ax
    mov word ptr [bx+2],ax
dyn_return:
    pop es
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop bp
    ret
; Release discarded string elements before freeing their array block.
; AX = new count (zero on ERASE), old block remains intact until allocation
; succeeds. Preserve transfers surviving element pointers without copying.
dyn_array_release:
    cmp byte ptr [bp-5],0
    je dyn_array_release_done
    mov bx,word ptr [bp-2]
    mov cx,word ptr [bx+2]
    mov si,word ptr [bx]
    cmp byte ptr [bp-6],1
    je dyn_array_keep
    xor ax,ax
dyn_array_keep:
    cmp ax,cx
    jae dyn_array_release_done
    sub cx,ax
    shl ax,1
    shl ax,1
    add si,ax
dyn_array_release_next:
    mov ax,word ptr [si]
    or ax,ax
    jz dyn_array_release_skip
    push cx
    push si
    call dyn_free_ax
    pop si
    pop cx
dyn_array_release_skip:
    add si,4
    loop dyn_array_release_next
dyn_array_release_done:
    ret
; Shared allocator for both dynamic strings and numeric arrays.
dyn_alloc:
    mov ax,64 ; LMEM_FIXED | LMEM_ZEROINIT
    push ax
    push cx
    @CALL KERNEL 5
    push ss
    pop ds
    ret
dyn_free:
    mov bx,word ptr [bp-2]
    cmp word ptr [bx+2],0 ; empty strings refer to immutable NUL byte
    je dyn_free_done
    mov ax,word ptr [bx]
    or ax,ax
    jz dyn_free_done
    call dyn_free_ax
    mov bx,word ptr [bp-2]
dyn_free_done:
    ret
dyn_free_ax:
    push ax
    @CALL KERNEL 7
    push ss
    pop ds
    ret
; Mode 3 replace, 4 append. Allocate before freeing either source or
; destination; self-assignment and self-concatenation are safe.
dyn_string:
    mov si,ax
    push si ; source, BP-14
    call dyn_strlen
    push cx ; source length, BP-16
    xor dx,dx
    cmp word ptr [bp-6],4
    jne dyn_string_total
    mov bx,word ptr [bp-2]
    mov si,word ptr [bx]
    call dyn_strlen
    mov dx,cx
dyn_string_total:
    push dx ; old length, BP-18
    mov cx,word ptr [bp-16]
    add cx,dx
    jc dyn_string_bad
    cmp cx,32767
    ja dyn_string_bad
    inc cx
    push cx ; allocation size, BP-20
    call dyn_alloc
    or ax,ax
    jz dyn_string_alloc_bad
    push ax ; new pointer, BP-22
    mov di,ax
    push ds
    pop es
    cld
    mov bx,word ptr [bp-2]
    mov si,word ptr [bx]
    mov cx,word ptr [bp-18]
    rep movsb
    mov si,word ptr [bp-14]
    mov cx,word ptr [bp-16]
    inc cx
    rep movsb
    call dyn_free
    pop ax
    pop cx
    mov word ptr [bx],ax
    mov word ptr [bx+2],cx
    jmp dyn_string_cleanup
dyn_string_alloc_bad:
    pop ax
dyn_string_bad:
    cmp byte ptr [bp-6],5
    jne dyn_string_cleanup
    ; On a read-copy failure, clear any old temporary rather than return
    ; stale text from a previous evaluation of the same expression site.
    mov bx,word ptr [bp-2]
    mov bx,word ptr [bx]
    or bx,bx
    jz dyn_string_cleanup
    ; Empty descriptor points to the immutable NUL, so writing a NUL is safe.
    mov byte ptr [bx],0
dyn_string_cleanup:
    add sp,6
    jmp dyn_return
dyn_strlen:
    mov bx,si
    xor cx,cx
dyn_strlen_next:
    cmp byte ptr [bx],0
    je dyn_strlen_done
    inc bx
    inc cx
    jmp dyn_strlen_next
dyn_strlen_done:
    ret
    @MARK 2
    ; AX index, BX descriptor, CX element size; BX=address or 0.
    cmp ax,word ptr [bx+2]
    jae dyn_invalid_index
    shl ax,1
    cmp cx,4
    jne dyn_index_word
    shl ax,1
dyn_index_word:
    add ax,word ptr [bx]
    mov bx,ax
    ret
dyn_invalid_index:
    xor bx,bx
    ret
    @MARK 3
