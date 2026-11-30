; Optional native PICTUREBOX. One monochrome GDI bitmap per control.
; Only linked when a PICTUREBOX declaration exists. No DIB-only APIs.
; Descriptor +6 points at {HBITMAP,width,height,initial filename offset}.
; Descriptor +4 bit 13 marks the live native child for callback lookup.
start:
    cmp word ptr [si],FPICT
    jne pic_native
    ; Reuse the existing WNDCLASS during registration; restore immediately.
    push word ptr [FWCLASS+2]
    push word ptr [FWCLASS+22]
    push word ptr [FWCLASS+16]
nb_pic_proc_patch:
    mov word ptr [FWCLASS+2],4660 ; patched absolute callback offset
    mov word ptr [FWCLASS+22],FPICT
    mov word ptr [FWCLASS+16],6
    @PTR FWCLASS
    @CALL USER 57
    push ss
    pop ds
    pop word ptr [FWCLASS+16]
    pop word ptr [FWCLASS+22]
    pop word ptr [FWCLASS+2]
    push word ptr [si+6]
    mov word ptr [si+6],FEMPTY
    call pic_native
    pop word ptr [si+6]
    or ax,ax
    jz pic_create_done
    mov word ptr [si],ax
    or word ptr [si+4],8192
    push ax
    mov bx,si
    mov bx,word ptr [si+6]
    mov ax,word ptr [bx+6]
    mov bx,si
    call pic_load
    pop ax
pic_create_done:
    ret
pic_native:
    @JMPPATCH
; AX=NUL terminated filename, BX=descriptor. Empty clears; invalid BMP
; or allocation failure preserves previous picture. All DOS/GDI handles
; are released on every path. BMP 40-byte INFOHEADER, 1bpp, BI_RGB only.
; Native DDB rows are word-aligned, top-down; BMP rows DWORD-aligned,
; bottom-up. Temporary buffer is a single native global-memory block.
pic_load:
    push bp
    mov bp,sp
    sub sp,90
    push bx
    push si
    push di
    push es
    mov dx,ax
    mov ax,word ptr [bx+6]
    mov word ptr [bp-2],ax
    mov ax,word ptr [bx]
    mov word ptr [bp-4],ax
    xor ax,ax
    mov word ptr [bp-8],ax
    mov word ptr [bp-10],ax
    mov word ptr [bp-14],ax
    mov word ptr [bp-16],ax
    mov word ptr [bp-24],ax
    mov si,dx
    cmp byte ptr [si],0
    je pic_commit
    mov ax,15616 ; DOS open read-only
    int 33
    jc pic_load_done
    mov word ptr [bp-6],ax
    mov bx,ax
    lea dx,[bp-90]
    mov cx,62
    mov ah,63
    int 33
    jc pic_close
    cmp ax,62
    jne pic_close
    cmp word ptr [bp-90],19778 ; BM
    jne pic_close
    cmp word ptr [bp-76],40
    jne pic_close
    cmp word ptr [bp-74],0
    jne pic_close
    mov ax,word ptr [bp-70] ; width high word
    or ax,word ptr [bp-66] ; height high word
    or ax,word ptr [bp-60] ; compression low
    or ax,word ptr [bp-58] ; compression high
    jnz pic_close
    cmp word ptr [bp-64],1 ; planes
    jne pic_close
    cmp word ptr [bp-62],1 ; bpp
    jne pic_close
    mov ax,word ptr [bp-72]
    or ax,ax
    jle pic_close
    mov word ptr [bp-14],ax
    mov ax,word ptr [bp-68]
    or ax,ax
    jle pic_close
    mov word ptr [bp-16],ax
    ; Require black and white palette, in either order; reserved ignored.
    mov ax,word ptr [bp-36]
    mov dl,byte ptr [bp-34]
    or ax,ax
    jnz pic_white_first
    or dl,dl
    jnz pic_close
    cmp word ptr [bp-32],65535
    jne pic_close
    cmp byte ptr [bp-30],255
    jne pic_close
    mov word ptr [bp-22],0
    jmp pic_palette_ok
pic_white_first:
    cmp ax,65535
    jne pic_close
    cmp dl,255
    jne pic_close
    cmp word ptr [bp-32],0
    jne pic_close
    cmp byte ptr [bp-30],0
    jne pic_close
    mov word ptr [bp-22],1
pic_palette_ok:
    mov ax,word ptr [bp-80] ; bfOffBits low
    mov cx,word ptr [bp-78]
    or cx,cx
    jnz pic_seek
    cmp ax,62
    jb pic_close
pic_seek:
    mov dx,ax
    mov ax,16896 ; DOS seek absolute
    int 33
    jc pic_close
    mov ax,word ptr [bp-14]
    add ax,15
    mov cl,4
    shr ax,cl
    shl ax,1
    mov word ptr [bp-18],ax ; DDB row bytes
    mov cx,ax
    neg cx
    and cx,2
    mov word ptr [bp-20],cx ; BMP row padding (0 or 2)
    mul word ptr [bp-16]
    or dx,dx
    jnz pic_close
    cmp ax,65520 ; native single-segment buffer, no huge pointers
    ja pic_close
    mov si,ax
    @PUSH 2 ; GMEM_MOVEABLE
    @PUSH 0
    push si
    @CALL KERNEL 15
    push ss
    pop ds
    or ax,ax
    jz pic_close
    mov word ptr [bp-8],ax
    push ax
    @CALL KERNEL 18
    push ss
    pop ds
    or dx,dx
    jz pic_free
    mov word ptr [bp-10],dx
    mov word ptr [bp-12],ax
    add ax,si
    jc pic_free
    mov word ptr [bp-26],ax
    mov ax,word ptr [bp-16]
    mov word ptr [bp-28],ax
pic_row:
    mov cx,word ptr [bp-18]
    sub word ptr [bp-26],cx
    mov dx,word ptr [bp-26]
    mov bx,word ptr [bp-6]
    push ds
    mov ds,word ptr [bp-10]
    mov ah,63
    int 33
    pop ds
    jc pic_free
    cmp ax,word ptr [bp-18]
    jne pic_free
    cmp word ptr [bp-22],0
    je pic_padding
    mov es,word ptr [bp-10]
    mov di,word ptr [bp-26]
    mov cx,word ptr [bp-18]
    shr cx,1
pic_invert:
    not word ptr es:[di]
    add di,2
    loop pic_invert
pic_padding:
    cmp word ptr [bp-20],0
    je pic_next_row
    ; Read padding rather than seeking beyond EOF (reject truncated BMP).
    lea dx,[bp-90]
    mov cx,2
    mov ah,63
    int 33
    jc pic_free
    cmp ax,2
    jne pic_free
pic_next_row:
    dec word ptr [bp-28]
    jnz pic_row
    push word ptr [bp-14]
    push word ptr [bp-16]
    @PUSH 1
    push ax ; AX=1 from preceding macro: 1 bit per pixel
    push word ptr [bp-10]
    push word ptr [bp-12]
    @CALL GDI 48
    push ss
    pop ds
    mov word ptr [bp-24],ax
pic_free:
    cmp word ptr [bp-10],0
    je pic_free_handle
    push word ptr [bp-8]
    @CALL KERNEL 19
    push ss
    pop ds
pic_free_handle:
    push word ptr [bp-8]
    @CALL KERNEL 17
    push ss
    pop ds
pic_close:
    mov bx,word ptr [bp-6]
    mov ah,62
    int 33
    cmp word ptr [bp-24],0
    je pic_load_done
pic_commit:
    mov si,word ptr [bp-2]
    mov ax,word ptr [si]
    or ax,ax
    jz pic_store
    push ax
    @CALL GDI 69
    push ss
    pop ds
pic_store:
    mov ax,word ptr [bp-24]
    mov word ptr [si],ax
    mov ax,word ptr [bp-14]
    mov word ptr [si+2],ax
    mov ax,word ptr [bp-16]
    mov word ptr [si+4],ax
    push word ptr [bp-4]
    @PUSH 0
    push ax
    @PUSH 1
    @CALL USER 125
    push ss
    pop ds
pic_load_done:
    pop es
    pop di
    pop si
    pop bx
    mov sp,bp
    pop bp
    ret
; Native child WndProc. Own Paint/Destroy, default other messages.
pic_wndproc:
    push bp
    mov bp,sp
    push ds
    push ss
    pop ds
    push si
    push di
    mov bx,FCHILD
    mov cx,word ptr [FCHILDCOUNT]
    or cx,cx
    jz pic_default
    mov ax,word ptr [bp+14]
pic_find:
    cmp ax,word ptr [bx]
    jne pic_find_next
    test word ptr [bx+4],8192
    jnz pic_found
pic_find_next:
    add bx,18
    loop pic_find
    jmp pic_default
pic_found:
    mov si,word ptr [bx+6]
    mov ax,word ptr [bp+12]
    cmp ax,15
    je pic_paint
    cmp ax,2
    je pic_destroy
    cmp ax,31 ; WM_CANCELMODE
    je pic_cancel
    cmp ax,513
    je pic_left
    cmp ax,516
    je pic_right
    cmp ax,519
    je pic_middle
    cmp ax,514
    je pic_up
    cmp ax,517
    je pic_up
    cmp ax,520
    je pic_up
    jmp pic_default
pic_left:
    mov ax,1
    jmp pic_down
pic_right:
    mov ax,2
    jmp pic_down
pic_middle:
    mov ax,4
pic_down:
    cmp word ptr [bx+16],0
    je pic_default
    mov word ptr [FMOUSEEVENT],ax
    mov ax,word ptr [bp+10]
    and ax,12
    shr ax,1
    shr ax,1
    mov word ptr [FMOUSEEVENT+2],ax
    mov ax,word ptr [bp+6]
    mov word ptr [FMOUSEEVENT+4],ax
    mov ax,word ptr [bp+8]
    mov word ptr [FMOUSEEVENT+6],ax
    mov ax,word ptr [bx+16]
    mov word ptr [FPENDING],ax
    @PUSH 18 ; VK_MENU (Alt)
    @CALL USER 106
    push ss
    pop ds
    test ax,32768
    jz pic_no_alt
    or word ptr [FMOUSEEVENT+2],4
pic_no_alt:
    mov ax,word ptr [bp+14]
    mov word ptr [FMOUSECAP],ax
    push ax
    @CALL USER 18
    push ss
    pop ds
    jmp pic_handled
pic_up:
    test word ptr [bp+10],19
    jnz pic_default
pic_cancel:
    call pic_release
    jmp pic_default
pic_release:
    mov ax,word ptr [bp+14]
    cmp ax,word ptr [FMOUSECAP]
    jne pic_release_done
    mov word ptr [FMOUSECAP],0
    @CALL USER 19
    push ss
    pop ds
pic_release_done:
    ret
pic_destroy:
    push si
    call pic_release
    pop si
    mov ax,word ptr [si]
    or ax,ax
    jz pic_handled
    mov word ptr [si],0
    push ax
    @CALL GDI 69
    push ss
    pop ds
    jmp pic_handled
pic_default:
    push word ptr [bp+14]
    push word ptr [bp+12]
    push word ptr [bp+10]
    push word ptr [bp+8]
    push word ptr [bp+6]
    @CALL USER 107
    jmp pic_return
pic_paint:
    sub sp,36 ; BP-42: PAINTSTRUCT (32), HDC and old bitmap
    push word ptr [bp+14]
    push ss
    lea ax,[bp-42]
    push ax
    @CALL USER 39
    push ss
    pop ds
    or ax,ax
    jz pic_end_paint
    cmp word ptr [si],0
    je pic_end_paint
    push ax
    @CALL GDI 52
    push ss
    pop ds
    or ax,ax
    jz pic_end_paint
    mov di,ax
    push di
    push word ptr [si]
    @CALL GDI 45
    push ss
    pop ds
    or ax,ax
    jz pic_delete_dc
    mov word ptr [bp-8],ax
    push word ptr [bp-42]
    @PUSH 0
    push ax
    push word ptr [si+2]
    push word ptr [si+4]
    push di
    @PUSH 0
    push ax
    @PUSH 204 ; SRCCOPY 00CC0020h
    @PUSH 32
    @CALL GDI 34
    push ss
    pop ds
    push di
    push word ptr [bp-8]
    @CALL GDI 45
    push ss
    pop ds
pic_delete_dc:
    push di
    @CALL GDI 68
    push ss
    pop ds
pic_end_paint:
    push word ptr [bp+14]
    push ss
    lea ax,[bp-42]
    push ax
    @CALL USER 40
    push ss
    pop ds
    add sp,36
pic_handled:
    xor ax,ax
    xor dx,dx
pic_return:
    pop di
    pop si
    pop ds
    mov sp,bp
    pop bp
    retf 10

; Clear drawing surface by repainting cached picture or background.
; BX=descriptor, picture ownership unchanged.
pic_clear:
    push word ptr [bx]
    xor ax,ax
    push ax
    push ax
    inc ax
    push ax
    @CALL USER 125
    push ss
    pop ds
    ret
