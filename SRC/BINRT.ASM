; Optional DOS 2 file/directory dispatcher. BX=shared FIO state, CX=mode,
; DX:AX=numeric value or AX=string pointer. Channel state supplied by caller.
; 0=open binary (read/write, create only if missing), 1/2=GET word/dword,
; 3/4=PUT word/dword, 5=SEEK absolute, 6=LOC, 7=LOF,
; 8=CHDIR, 9=MKDIR, 10=RMDIR, 11=CURDIR$ (AX=68-byte buffer).
; 12=GET fixed STRING, 13=PUT STRING.
start:
    mov di,bx
    mov word ptr [di+2],0
    cmp cx,8
    jb binary_channel
    cmp cx,12
    jb directory
binary_channel:
    or cx,cx
    jz binary_open
    mov bx,word ptr [di]
    or bx,bx
    jz closed
    dec bx
    cmp cx,12
    jae string_io
    cmp cx,5
    jae position
    mov si,cx
    push dx
    push ax
    mov dx,sp
    mov cx,2
    test si,1
    jnz transfer_width
    inc cx
    inc cx
transfer_width:
    mov ah,63
    cmp si,3
    jb transfer
    inc ah
transfer:
    int 33
    jc transfer_error
    cmp ax,cx
    jne transfer_short
    pop ax
    pop dx
    clc
    ret
transfer_short:
    mov ax,38 ; unexpected EOF
    cmp si,3
    jb transfer_error
    mov ax,112 ; short write
transfer_error:
    pop cx
    pop cx
    jmp error
closed:
    mov ax,6
    jmp error
binary_open:
    cmp word ptr [di],0
    jne already_open
    mov dx,ax
    mov ax,15618 ; 3D02h read/write
    int 33
    jnc open_done
    cmp ax,2
    jne error
    xor cx,cx
    mov ax,15360
    int 33
    jc error
open_done:
    inc ax
    mov word ptr [di],ax
    clc
    ret
already_open:
    mov ax,4
    jmp error
position:
    cmp cx,5
    jne query
    or dx,dx
    js invalid
    mov cx,dx
    mov dx,ax
    mov ax,16896 ; SEEK from start
    jmp seek
query:
    mov si,cx
    xor cx,cx
    xor dx,dx
    mov ax,16897 ; current position
    int 33
    jc error
    cmp si,7
    jne success
    push dx
    push ax
    xor cx,cx
    xor dx,dx
    mov ax,16898 ; seek end
    int 33
    jc transfer_error
    pop si
    pop cx
    push dx
    push ax
    mov dx,si
    mov ax,16896
    int 33
    mov si,ax
    pop ax
    pop dx
    jnc success
    mov ax,si
    jmp error
seek:
    int 33
    jc error
success:
    clc
    ret
invalid:
    mov ax,87
error:
    mov word ptr [di+2],ax
    xor ax,ax
    xor dx,dx
    stc
    ret
directory:
    cmp cx,11
    je current_dir
    mov dx,ax
    mov si,ax
    cmp byte ptr [si],0
    je invalid
    cld
validate_dir:
    lodsb
    cmp al,42
    je invalid
    cmp al,63
    je invalid
    or al,al
    jnz validate_dir
    ; DOS AH 3Bh CHDIR, 39h MKDIR, 3Ah RMDIR.
    mov ah,59
    cmp cx,8
    je directory_call
    mov ah,57
    cmp cx,9
    je directory_call
    inc ah
directory_call:
    int 33
    jc error
    mov ax,1
    ret
current_dir:
    mov si,ax
    mov ah,25 ; current drive
    int 33
    add al,65
    mov byte ptr [si],al
    mov word ptr [si+1],23610 ; ':' '\'
    add si,3
    mov byte ptr [si],0
    xor dx,dx
    mov ah,71 ; 47h get current directory, DS:SI
    int 33
    jnc success
    mov byte ptr [si-3],0
    jmp error

; Ordinary binary STRING record: little-endian word length, then bytes.
; GET: AX=scratch (capacity+1), DX=capacity, SI=fixed destination.
; PUT: AX=terminated source. Do not issue zero-length DOS writes.
string_io:
    cmp cx,13
    je string_put
    push si ; destination
    push ax ; scratch
    push dx ; capacity
    lea dx,[di+6]
    mov cx,2
    mov ah,63
    call string_transfer
    pop dx
    pop si
    jc string_get_fail
    mov cx,word ptr [di+6]
    cmp cx,dx
    ja string_get_big
    push si
    jcxz string_get_empty
    mov dx,si
    mov ah,63
    call string_transfer
    jc string_get_fail2
    ; Reject NUL (Micro STRING representation is terminated text).
    mov dx,cx
    cld
string_get_scan:
    lodsb
    or al,al
    jz string_get_nul
    loop string_get_scan
    jmp string_get_commit
string_get_empty:
    xor dx,dx
string_get_commit:
    mov byte ptr [si],0
    pop si
    pop cx ; destination
    push di
    mov di,cx
    mov cx,dx
    inc cx
    push es
    push ds
    pop es
    cld
    rep movsb
    pop es
    pop di
    clc
    ret
string_get_nul:
    mov ax,13
    jmp string_get_fail2
string_get_big:
    mov ax,122
    jmp string_get_fail
string_get_fail2:
    pop si
string_get_fail:
    pop si
    jmp error
string_put:
    mov si,ax
    push ax
    xor cx,cx
    cld
string_put_len:
    lodsb
    or al,al
    jz string_put_header
    inc cx
    jmp string_put_len
string_put_header:
    mov word ptr [di+6],cx
    lea dx,[di+6]
    mov cx,2
    mov ah,64
    call string_transfer
    pop dx
    jc error
    mov cx,word ptr [di+6]
    jcxz string_put_done
    mov ah,64
    call string_transfer
    jc error
string_put_done:
    clc
    ret
string_transfer:
    push si
    push ax
    int 33
    pop si
    jc string_transfer_done
    cmp ax,cx
    je string_transfer_done
    mov ax,38
    cmp si,16384
    jb string_transfer_short
    mov ax,112
string_transfer_short:
    stc
string_transfer_done:
    pop si
    ret
