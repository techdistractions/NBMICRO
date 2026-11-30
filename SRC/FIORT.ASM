; Demand-linked native DOS text I/O, one state per call. BX=state,
; AX=operation, DX=path/buffer, CX=capacity. DS points to guest DGROUP.
; State: handle+1 (0 closed), last DOS error, CRLF, one-byte scratch.
start:
    mov di,bx
    mov word ptr [di+2],0
    cmp ax,6
    je fio_open
    cmp ax,2
    jb fio_open
    mov bx,word ptr [di]
    or bx,bx
    jnz fio_handle
    mov ax,6
    jmp fio_error
fio_handle:
    dec bx
    cmp ax,2
    je fio_print
    cmp ax,3
    je fio_line
    cmp ax,4
    je fio_close
    cmp ax,7
    je fio_document
    cmp ax,8
    je fio_raw_write
    jmp fio_eof
fio_open:
    cmp word ptr [di],0
    je fio_open_new
    mov ax,4
    jmp fio_error
fio_open_new:
    cmp ax,6
    je fio_append
    or ax,ax
    jnz fio_create
    mov ax,15616 ; 3D00h read-only
    jmp fio_dos_open
fio_create:
    xor cx,cx
    mov ax,15360 ; 3C00h create/truncate
fio_dos_open:
    int 33
    jc fio_error
    inc ax
    mov word ptr [di],ax
    ret
; APPEND: open existing write-only, seek EOF; create only if file missing.
; Keep original error across cleanup, and retain handle if CLOSE fails.
fio_append:
    mov ax,15617 ; 3D01h write-only
    int 33
    jnc fio_append_seek
    cmp ax,2
    je fio_create
    jmp fio_error
fio_append_seek:
    mov bx,ax
    inc ax
    mov word ptr [di],ax
    xor cx,cx
    xor dx,dx
    mov ax,16898 ; 4202h seek from EOF
    int 33
    jnc fio_append_done
    push ax
    mov ah,62
    int 33
    jc fio_append_keep
    mov word ptr [di],0
fio_append_keep:
    pop ax
    jmp fio_error
fio_append_done:
    ret
fio_close:
    mov ah,62
    int 33
    jc fio_error
    mov word ptr [di],0
    ret
fio_print:
    call fio_raw_write_core
    jc fio_error
    jmp fio_newline
fio_raw_write:
    call fio_raw_write_core
    jc fio_error
    ret
fio_raw_write_core:
    mov si,dx
    xor cx,cx
fio_len:
    cmp byte ptr [si],0
    je fio_write
    inc si
    inc cx
    jmp fio_len
fio_write:
    ; DOS zero-byte write truncates at current offset: never issue one.
    or cx,cx
    jz fio_raw_empty
    jmp fio_write_part
fio_raw_empty:
    clc
    ret
fio_newline:
    mov dx,di
    add dx,4
    mov cx,2
    call fio_write_part
    jc fio_error
    ret
fio_write_part:
    mov ah,64
    int 33
    jc fio_write_ret
    cmp ax,cx
    je fio_write_ret
    mov ax,112 ; short write / disk full
    stc
fio_write_ret:
    ret
fio_line:
    mov si,dx
    mov word ptr [di+6],0
    mov byte ptr [si],0
fio_read_next:
    push cx
    mov dx,di
    add dx,6
    mov cx,1
    mov ah,63
    int 33
    pop cx
    jc fio_error
    or ax,ax
    jz fio_read_done
    mov al,byte ptr [di+6]
    cmp al,10
    je fio_read_done
    cmp al,13
    je fio_read_next
    or cx,cx
    jz fio_read_next
    mov byte ptr [si],al
    inc si
    mov byte ptr [si],0
    dec cx
    jmp fio_read_next
fio_read_done:
    ret
 ; INPUT$ into fixed STRING: SI=requested signed INTEGER, CX=capacity.
; Clip to capacity and read exactly up to requested bytes. Short EOF is valid.
; NUL cannot be represented by the existing terminated text representation.
fio_document:
    or si,si
    jns fio_count_positive
    xor si,si
fio_count_positive:
    cmp si,cx
    jae fio_count_ready
    mov cx,si
fio_count_ready:
    mov si,dx
    jcxz fio_document_done
    mov ah,63
    int 33
    jc fio_document_fail
    mov cx,ax
    jcxz fio_document_done
fio_document_scan:
    cmp byte ptr [si],0
    je fio_document_binary
    inc si
    loop fio_document_scan
fio_document_done:
    mov byte ptr [si],0
    ret
fio_document_binary:
    mov ax,13
fio_document_fail:
    mov si,dx
    mov byte ptr [si],0
    jmp fio_error
fio_eof:
    ; Probe one byte, then seek back so EOF does not consume input.
    mov dx,di
    add dx,6
    mov cx,1
    mov ah,63
    int 33
    jc fio_eof_error
    or ax,ax
    jz fio_at_end
    mov cx,65535
    mov dx,65535
    mov ax,16897 ; 4201h seek relative -1
    int 33
    jc fio_eof_error
    xor ax,ax
    ret
fio_eof_error:
    mov word ptr [di+2],ax
fio_at_end:
    mov ax,1
    ret
fio_error:
    mov word ptr [di+2],ax
    mov ax,1
    ret
